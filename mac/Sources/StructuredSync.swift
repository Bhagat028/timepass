import AppKit
import FocusCore
import SQLite3

/// Read-only projection of Structured's local Core Data store into the planner
/// task shape. Structured (com.leomehlig.today) keeps its tasks in an
/// NSPersistentCloudKitContainer SQLite store inside its App Group container.
/// Timepass Panel is unsandboxed (ad-hoc signed, no entitlements — see
/// mac/build.sh) so it reads that file directly as the same macOS user; no
/// Calendar-style permission prompt applies here.
///
/// Verified against Structured 4.5.3 (2026-08-03) and 5.0.1 (2026-12-15) — schema facts
/// live next to the row structs in FocusCore/StructuredMapping.swift.
final class StructuredSync {
    private static let fixedContainerPath =
        NSHomeDirectory() + "/Library/Group Containers/group.com.leomehlig.today"
    private static let storeFileName = "Today.sqlite"
    private static let customPathDefaultsKey = "structuredSyncCustomContainerPath"

    private static let structuredBundleID = "com.leomehlig.today"
    /// Consecutive failures before the day is blanked. A refresh can fail for a
    /// second or two while CloudKit replaces the store, and showing yesterday's
    /// schedule through that is far better than showing an empty day. Three
    /// failures in a row is a real outage, and at that point stale is worse.
    private static let failuresBeforeBlanking = 3

    private let defaults: UserDefaults
    private let onChange: () -> Void
    private var refreshTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var structuredAppObserver: NSObjectProtocol?
    private var storeWatcher: FileWatcher?
    private var watchedDirectory: URL?
    private var refreshInFlight = false
    private var consecutiveFailures = 0

    private(set) var projectedTasks: [[String: Any]] = []
    private(set) var lastRefreshDate: Date?
    private(set) var skippedUnknownTypeCount = 0
    private var lastError: String?

    init(defaults: UserDefaults = .standard, onChange: @escaping () -> Void) {
        self.defaults = defaults
        self.onChange = onChange
    }

    private var containerPath: String {
        defaults.string(forKey: Self.customPathDefaultsKey) ?? Self.fixedContainerPath
    }

    private var storeURL: URL? {
        let path = "\(containerPath)/\(Self.storeFileName)"
        return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    /// Whether Structured's tasks have been read.
    var isConnected: Bool { lastError == nil && storeURL != nil && lastRefreshDate != nil }

    var statusDescription: String {
        if let lastError { return lastError }
        guard storeURL != nil else { return "Structured data not found" }
        guard let lastRefreshDate else { return "Not yet synced" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        let unknown = skippedUnknownTypeCount > 0 ? " · \(skippedUnknownTypeCount) skipped" : ""
        return "Synced \(formatter.string(from: lastRefreshDate)) · \(projectedTasks.count) tasks\(unknown)"
    }

    func start() {
        // Tear down first rather than guarding on one observer being nil. The old
        // guard assumed every piece of state was set and cleared together, which
        // silently leaked the timer the moment that stopped being true.
        stop()

        let center = NSWorkspace.shared.notificationCenter
        wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }

        // Structured checkpoints its store on quit, so a termination is the single
        // most reliable "there is new data" signal available to us. Launch is worth
        // watching too — it means the user is about to edit something.
        structuredAppObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in self?.refreshIfStructured(note) }

        refreshTimer = makeTimer()
        startWatchingStore()

        // Synchronous on purpose — see the call site in AppDelegate.
        refreshSynchronously()
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        let center = NSWorkspace.shared.notificationCenter
        if let wakeObserver { center.removeObserver(wakeObserver) }
        wakeObserver = nil
        // The old stop() removed nothing here because nothing was ever registered.
        if let structuredAppObserver { center.removeObserver(structuredAppObserver) }
        structuredAppObserver = nil
        storeWatcher = nil
        watchedDirectory = nil
    }

    /// A five-minute backstop, not the primary trigger — the file watcher is. It
    /// earns its keep across sleep, where filesystem events that happened while we
    /// were not running are simply never delivered.
    ///
    /// `.common`, not the `.default` mode `Timer.scheduledTimer` installs: a
    /// `.default`-mode timer is suspended for the entire time a menu is tracking,
    /// a panel is being dragged, or an alert is up. That is exactly the shape of
    /// "open the menu, see stale data, click Refresh now".
    private func makeTimer() -> Timer {
        let timer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func refreshIfStructured(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.bundleIdentifier == Self.structuredBundleID else { return }
        refresh()
    }

    /// Watches the container directory so an edit in Structured lands here without
    /// anyone clicking anything. Re-pointed whenever the store's directory changes
    /// — a custom folder being connected, or the store appearing for the first time
    /// after it was previously missing.
    private func startWatchingStore() {
        let directory = URL(fileURLWithPath: containerPath)
        guard watchedDirectory != directory || storeWatcher == nil else { return }
        storeWatcher = FileWatcher(directory: directory) { [weak self] in self?.refresh() }
        watchedDirectory = storeWatcher == nil ? nil : directory
    }

    /// Fallback for when the fixed path is absent (different Structured
    /// version, different Mac). Timepass is unsandboxed, so a plain
    /// remembered path is enough — no security-scoped bookmark needed.
    func connectDataFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.prompt = "Connect"
        // Start inside the folder, so connecting is one click. Choosing it here
        // is also what lets macOS grant access to another app's data: a
        // background refresh never gets to show that permission prompt.
        panel.directoryURL = URL(fileURLWithPath: Self.fixedContainerPath)
        panel.message = "Choose Structured's Group Containers folder " + "(Library/Group Containers/group.com.leomehlig.today)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        defaults.set(url.path, forKey: Self.customPathDefaultsKey)
        startWatchingStore()
        refresh()
    }

    private struct Projection {
        let tasks: [[String: Any]]
        let skipped: Int
    }

    /// The everyday path: a file copy plus a full SQLite read is far too much to do
    /// on the main thread when the trigger is the user showing the panel.
    /// Coalesced, because the file watcher, the backstop timer, and the menu can
    /// all ask at once.
    func refresh() {
        guard !refreshInFlight else { return }
        guard let storeURL else { applyMissingStore(); return }
        refreshInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.project(storeURL: storeURL) }
            DispatchQueue.main.async {
                self.refreshInFlight = false
                self.apply(result)
            }
        }
    }

    /// Blocks the caller. Only `start()` may use this, and only because the page's
    /// first `TIMEPASS_TASKS` injection has to carry these tasks — see the call
    /// site in AppDelegate.applicationDidFinishLaunching.
    func refreshSynchronously() {
        guard let storeURL else { applyMissingStore(); return }
        apply(Result { try project(storeURL: storeURL) })
    }

    /// Pure with respect to this object's state, so it is safe off the main thread.
    /// Everything it learns comes back in the return value.
    private func project(storeURL: URL) throws -> Projection {
        let snapshotDir = try snapshot(storeURL: storeURL)
        defer { try? FileManager.default.removeItem(at: snapshotDir) }
        let snapshotPath = snapshotDir.appendingPathComponent(Self.storeFileName).path
        return try projectTasks(fromSnapshot: snapshotPath)
    }

    private func apply(_ result: Result<Projection, Error>) {
        switch result {
        case .success(let projection):
            consecutiveFailures = 0
            lastError = nil
            lastRefreshDate = Date()
            skippedUnknownTypeCount = projection.skipped
            NSLog("TimepassPanel: Structured sync read \(projection.tasks.count) tasks (\(projection.skipped) skipped)")
            publish(projection.tasks)
        case .failure(let error):
            lastError = "Structured sync failed: \(error.localizedDescription)"
            NSLog("TimepassPanel: Structured sync failed — \(error.localizedDescription)")
            noteFailure()
        }
        recordStatus()
    }

    /// The menu's status line, kept in defaults too, so a sync problem can be
    /// read with `defaults read com.bhagat.timepasspanel structuredSyncLastStatus`
    /// without opening the menu.
    private func recordStatus() {
        defaults.set(
            "\(ISO8601DateFormatter().string(from: Date())) \(statusDescription)",
            forKey: "structuredSyncLastStatus")
    }

    private func applyMissingStore() {
        lastError = "Structured data not found"
        // Logged because macOS's privacy block on another app's container looks
        // exactly like a missing file from here; the log is where to tell them apart.
        NSLog("TimepassPanel: Structured data not found at \(containerPath)")
        // The store can vanish for a moment while CloudKit replaces it. Treat that
        // like any other failure rather than blanking the day on the first miss.
        noteFailure()
        // The path may have just appeared, or may have moved.
        startWatchingStore()
        recordStatus()
    }

    /// Keeps the last good schedule on screen through a transient failure, but
    /// stops claiming it after three in a row. `onChange` fires either way so the
    /// menu's status line is never lying about when the last sync happened.
    private func noteFailure() {
        consecutiveFailures += 1
        if consecutiveFailures >= Self.failuresBeforeBlanking, !projectedTasks.isEmpty {
            publish([])
        } else {
            onChange()
        }
    }

    private func publish(_ tasks: [[String: Any]]) {
        projectedTasks = tasks
        onChange()
    }

    // MARK: - Snapshot (never touch the live files)

    private func snapshot(storeURL: URL) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TimepassStructuredSnapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // From here on, clean up our own partial directory before rethrowing —
        // refresh()'s cleanup defer is only registered once this function returns
        // a value, so if copyItem throws partway (disk full, transient I/O error,
        // source briefly unavailable during CloudKit maintenance) the caller would
        // never get a chance to remove this UUID-named directory, leaking one on
        // every failed refresh cycle (every 5 minutes, plus on wake).
        do {
            let dest = dir.appendingPathComponent(Self.storeFileName)
            try FileManager.default.copyItem(at: storeURL, to: dest)
            for suffix in ["-wal", "-shm"] {
                let src = URL(fileURLWithPath: storeURL.path + suffix)
                if FileManager.default.fileExists(atPath: src.path) {
                    try? FileManager.default.copyItem(at: src, to: URL(fileURLWithPath: dest.path + suffix))
                }
            }
            return dir
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    // MARK: - SQLite

    enum SyncError: LocalizedError {
        case openFailed(String)
        case queryFailed(String)
        var errorDescription: String? {
            switch self {
            case .openFailed(let m): return "couldn't open store: \(m)"
            case .queryFailed(let m): return "query failed: \(m)"
            }
        }
    }

    /// Returns its findings rather than writing them to `self`: this runs on a
    /// background queue, and `skippedUnknownTypeCount` is read from the main thread
    /// when the menu is built.
    private func projectTasks(fromSnapshot path: String) throws -> Projection {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            throw SyncError.openFailed(message)
        }
        defer { sqlite3_close(db) }

        // "today" here must agree with index.html's dateKey(new Date()), which
        // reads the browser's LOCAL year/month/day (getFullYear/getMonth/getDate)
        // — that's the JS-side definition of "today" that decides which rendered
        // arcs match. It must NOT be a pure UTC epoch-day division: a plain
        // Int(Date().timeIntervalSince1970 / 86400) reports yesterday's UTC day
        // for the whole local-midnight-to-UTC-midnight window every day (e.g.
        // 00:00-05:30 in IST, UTC+5:30), silently mislabeling recurring
        // occurrences with yesterday's date and making them vanish from the UI
        // with no error. So: take today's local Y/M/D, then re-encode that Y/M/D
        // as a UTC midnight instant — this yields the day-index that
        // StructuredMapping.swift's dateString(forDayIndex:)/weekday(forDayIndex:)
        // (both UTC-pinned, and correct — do not change them) will decode back
        // into that same local calendar day. StructuredMapping.swift's UTC
        // day-index decoding is a separate, still-correct concern from this
        // local/UTC anchor conversion — don't conflate the two again.
        let localComponents = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        let todayAnchor = utcCalendar.date(from: localComponents) ?? Date()
        let today = Int(todayAnchor.timeIntervalSince1970 / 86400)
        let dayRange = (today - 30)...(today + 181)

        let taskRows = try queryTasks(db)
        let subtaskRows = try querySubtasks(db)
        let subtasksByTask = Dictionary(grouping: subtaskRows, by: { $0.taskPK })
        var tasksByPK: [Int64: StructuredTaskRow] = [:]
        for row in taskRows { tasksByPK[row.pk] = row }

        var results: [[String: Any]] = []
        var unknownType = 0
        for row in taskRows where row.entity == 7 {
            guard let day = row.dayIndex, dayRange.contains(day) else { continue }
            if row.type != 0 { unknownType += 1; continue }
            if let projected = projectStructuredTask(row, subtasks: subtasksByTask[row.pk] ?? []) {
                results.append(projected)
            }
        }

        let occurrences = try queryOccurrences(db)
        let occurrencesByTemplate = Dictionary(
            grouping: occurrences.filter { dayRange.contains($0.dayIndex) },
            by: { $0.recurringPK })
        for template in taskRows where template.entity == 8 {
            let rule = try recurrenceRule(db, templatePK: template.pk)
            // Dictionary(uniqueKeysWithValues:) would crash (precondition failure,
            // uncatchable by the do/catch in refresh()) if ZRECURRINGOCCURRENCE ever
            // has two rows for the same (recurringPK, dayIndex) — plausible during
            // CloudKit sync. Row order here isn't meaningful either way (no ORDER BY),
            // so degrade by keeping whichever row is last in iteration order rather
            // than crashing.
            let byDay = Dictionary(
                (occurrencesByTemplate[template.pk] ?? []).map { ($0.dayIndex, $0) },
                uniquingKeysWith: { _, latest in latest })
            results += expandRecurringOccurrences(
                template: template, rule: rule, occurrencesByDay: byDay,
                detachedTasks: tasksByPK, subtasksByTask: subtasksByTask, dayRange: dayRange)
        }

        return Projection(tasks: results, skipped: unknownType)
    }

    /// Core Data numbers its entities alphabetically, so any entity Structured adds
    /// shifts the rest: 5.0.1 moved Task from 7 to 9 and Recurring from 8 to 10,
    /// and a hardcoded number then matches nothing, without an error. The names
    /// are stable, so look the numbers up and fail loudly if a name is gone.
    private func entityNumber(_ db: OpaquePointer, named name: String) throws -> Int64 {
        var statement: OpaquePointer?
        guard
            sqlite3_prepare_v2(
                db, "SELECT Z_ENT FROM Z_PRIMARYKEY WHERE Z_NAME = '\(name)'",
                -1, &statement, nil) == SQLITE_OK
        else {
            throw SyncError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw SyncError.queryFailed("Structured's data has no \(name) table")
        }
        return sqlite3_column_int64(statement, 0)
    }

    private func queryTasks(_ db: OpaquePointer) throws -> [StructuredTaskRow] {
        let taskEntity = try entityNumber(db, named: "Task")
        let recurringEntity = try entityNumber(db, named: "Recurring")
        // Reported as 7 and 8, the numbers StructuredTaskRow documents.
        let sql = """
            SELECT Z_PK, CASE Z_ENT WHEN \(taskEntity) THEN 7 ELSE 8 END, ZID, ZTITLE, ZSTART, ZDURATION, ZCD_ALL_DAY, ZCOMPLETED,
                   ZCD_DAY, ZCD_COLOR, ZICON, ZCUSTOMICON, ZTYPE, ZCD_DELETED, ZCD_HIDDEN, ZCD_INBOX
            FROM ZTASK WHERE Z_ENT IN (\(taskEntity), \(recurringEntity))
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SyncError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        var rows: [StructuredTaskRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(
                StructuredTaskRow(
                    pk: sqlite3_column_int64(statement, 0),
                    entity: sqlite3_column_int64(statement, 1),
                    id: columnBlob(statement, 2) ?? Data(),
                    title: columnText(statement, 3),
                    startHours: columnIsNull(statement, 4) ? nil : sqlite3_column_double(statement, 4),
                    durationMinutes: columnIsNull(statement, 5) ? nil : Int(sqlite3_column_int64(statement, 5)),
                    allDay: sqlite3_column_int64(statement, 6) != 0,
                    completed: sqlite3_column_int64(statement, 7) != 0,
                    dayIndex: columnIsNull(statement, 8) ? nil : Int(sqlite3_column_int64(statement, 8)),
                    colorHex: columnText(statement, 9),
                    icon: columnText(statement, 10),
                    customIcon: sqlite3_column_int64(statement, 11) != 0,
                    type: sqlite3_column_int64(statement, 12),
                    deleted: sqlite3_column_int64(statement, 13) != 0,
                    hidden: sqlite3_column_int64(statement, 14) != 0,
                    inbox: sqlite3_column_int64(statement, 15) != 0))
        }
        return rows
    }

    private func querySubtasks(_ db: OpaquePointer) throws -> [StructuredSubtaskRow] {
        let sql = "SELECT ZCD_TASK, ZCD_TITLE, ZCD_COMPLETION_DATE, ZCD_DELETED FROM ZSUBTASK"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SyncError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        var rows: [StructuredSubtaskRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(
                StructuredSubtaskRow(
                    taskPK: sqlite3_column_int64(statement, 0),
                    title: columnText(statement, 1) ?? "",
                    completed: !columnIsNull(statement, 2),
                    deleted: sqlite3_column_int64(statement, 3) != 0))
        }
        return rows
    }

    private func queryOccurrences(_ db: OpaquePointer) throws -> [StructuredRecurringOccurrenceRow] {
        let sql = """
            SELECT ZCD_RECURRING, ZCD_DAY, ZCD_DELETED, ZCD_DETACHED, ZCD_DETACHED_TASK, ZCD_COMPLETION_DATE
            FROM ZRECURRINGOCCURRENCE
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SyncError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        var rows: [StructuredRecurringOccurrenceRow] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(
                StructuredRecurringOccurrenceRow(
                    recurringPK: sqlite3_column_int64(statement, 0),
                    dayIndex: Int(sqlite3_column_int64(statement, 1)),
                    deleted: sqlite3_column_int64(statement, 2) != 0,
                    detached: sqlite3_column_int64(statement, 3) != 0,
                    detachedTaskPK: columnIsNull(statement, 4) ? nil : sqlite3_column_int64(statement, 4),
                    completed: !columnIsNull(statement, 5)))
        }
        return rows
    }

    private func recurrenceRule(_ db: OpaquePointer, templatePK: Int64) throws -> StructuredRecurrenceRule {
        let sql = """
            SELECT ZRECURRINGTYPE, ZINTERVAL, ZSUNDAY, ZMONDAY, ZTUESDAY, ZWEDNESDAY, ZTHURSDAY, ZFRIDAY, ZSATURDAY,
                   ZSTARTDAY, ZENDDAYNUMBER
            FROM ZTASK WHERE Z_PK = ?1
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SyncError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, templatePK)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return StructuredRecurrenceRule(
                recurringType: -1, interval: 1,
                weekdayMask: Array(repeating: false, count: 7),
                startDay: nil, endDayNumber: nil)
        }
        let mask = (2...8).map { sqlite3_column_int64(statement, Int32($0)) != 0 }
        return StructuredRecurrenceRule(
            recurringType: sqlite3_column_int64(statement, 0),
            interval: sqlite3_column_int64(statement, 1),
            weekdayMask: mask,
            startDay: columnIsNull(statement, 9) ? nil : Int(sqlite3_column_int64(statement, 9)),
            endDayNumber: columnIsNull(statement, 10) ? nil : Int(sqlite3_column_int64(statement, 10)))
    }

    private func columnIsNull(_ statement: OpaquePointer?, _ index: Int32) -> Bool {
        sqlite3_column_type(statement, index) == SQLITE_NULL
    }

    private func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String? {
        guard !columnIsNull(statement, index), let cString = sqlite3_column_text(statement, index) else {
            return nil
        }
        return String(cString: cString)
    }

    private func columnBlob(_ statement: OpaquePointer?, _ index: Int32) -> Data? {
        guard !columnIsNull(statement, index) else { return nil }
        guard let bytes = sqlite3_column_blob(statement, index) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        return Data(bytes: bytes, count: count)
    }
}
