import AppKit
import FocusCore
import SQLite3

/// Past days from the usage history macOS keeps for itself.
///
/// Undocumented, and readable only with Full Disk Access, so this runs when
/// asked and never in the background. It only fills days Timepass has no record
/// of, which makes it safe to run twice.
enum ScreenTimeImport {
    enum Outcome {
        case denied
        case unreadable(String)
        case days([ActivityDay], websites: Int)
    }

    private static let source = NSHomeDirectory() + "/Library/Application Support/Knowledge/knowledgeC.db"

    static func read(daysBack: Int = 30) -> Outcome {
        let files = FileManager.default
        guard let handle = FileHandle(forReadingAtPath: source) else {
            return files.fileExists(atPath: source) ? .denied : .unreadable("macOS keeps no usage history here")
        }
        try? handle.close()

        // Work on a copy: the live file belongs to a running system service.
        let dir = files.temporaryDirectory.appendingPathComponent("TimepassUsage-\(UUID().uuidString)")
        defer { try? files.removeItem(at: dir) }
        let copy = dir.appendingPathComponent("usage.db").path
        do {
            try files.createDirectory(
                at: dir, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            try files.copyItem(atPath: source, toPath: copy)
            try? files.copyItem(atPath: source + "-wal", toPath: copy + "-wal")
        } catch { return .unreadable(error.localizedDescription) }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(copy, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            return .unreadable("the history file could not be opened")
        }
        let since = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-Double(daysBack) * 86_400)
        guard let apps = spans(db, stream: "/app/usage", column: "o.ZVALUESTRING", since: since) else {
            return .unreadable("macOS changed the format: \(String(cString: sqlite3_errmsg(db)))")
        }
        // Websites are a bonus: without them the browser is still counted as itself.
        let sites =
            (domainColumn(db).flatMap {
                spans(db, stream: "/app/webUsage", column: "m.\"\($0)\"", since: since)
            } ?? []).compactMap { span -> ActivitySegment? in
                let text = span.key.contains("://") ? span.key : "https://\(span.key)"
                return ActivityDay.siteKey(text).map { ActivitySegment(key: $0, start: span.start, end: span.end) }
            }
        let browsers = Set(BrowserTarget.all.map(\.bundleID))
        return .days(
            ActivityDay.imported(ActivityDay.overlay(sites: sites, on: apps, browsers: browsers), name: name),
            websites: sites.count)
    }

    /// The column's full name carries a framework prefix that has changed before.
    private static func domainColumn(_ db: OpaquePointer?) -> String? {
        var rows: OpaquePointer?
        defer { sqlite3_finalize(rows) }
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(ZSTRUCTUREDMETADATA)", -1, &rows, nil) == SQLITE_OK else { return nil }
        var names: [String] = []
        while sqlite3_step(rows) == SQLITE_ROW {
            if let text = sqlite3_column_text(rows, 1) { names.append(String(cString: text)) }
        }
        return names.first { $0.uppercased().contains("WEBDOMAIN") && !$0.contains("\"") }
            ?? names.first { $0.uppercased().contains("WEBPAGEURL") && !$0.contains("\"") }
    }

    private static func spans(_ db: OpaquePointer?, stream: String, column: String, since: Date) -> [ActivitySegment]? {
        // A device id means the row was synced from an iPhone or another Mac.
        let sql = """
            SELECT \(column), o.ZSTARTDATE, o.ZENDDATE FROM ZOBJECT o
            LEFT JOIN ZSOURCE s ON o.ZSOURCE = s.Z_PK
            LEFT JOIN ZSTRUCTUREDMETADATA m ON o.ZSTRUCTUREDMETADATA = m.Z_PK
            WHERE o.ZSTREAMNAME = '\(stream)' AND s.ZDEVICEID IS NULL
              AND \(column) IS NOT NULL AND o.ZENDDATE > o.ZSTARTDATE AND o.ZSTARTDATE > ?
            """
        var rows: OpaquePointer?
        defer { sqlite3_finalize(rows) }
        guard sqlite3_prepare_v2(db, sql, -1, &rows, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_double(rows, 1, since.timeIntervalSinceReferenceDate)
        var spans: [ActivitySegment] = []
        while sqlite3_step(rows) == SQLITE_ROW {
            guard let id = sqlite3_column_text(rows, 0) else { continue }
            spans.append(
                ActivitySegment(
                    key: String(cString: id),
                    start: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(rows, 1)),
                    end: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(rows, 2))))
        }
        return spans
    }

    private static func name(_ bundleID: String) -> String {
        if bundleID.hasPrefix("site:") { return String(bundleID.dropFirst(5)) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return url.deletingPathExtension().lastPathComponent
    }
}
