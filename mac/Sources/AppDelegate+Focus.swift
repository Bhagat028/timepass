import AppKit
import FocusCore

extension AppDelegate {

    var activeSessionEndsAt: Date? {
        guard case .running(let session) = engine.state else { return nil }
        return session.endsAt
    }

    /// What is being enforced right now, whatever started it. A manual block wins
    /// while it runs; otherwise it is whatever the schedule armed.
    var enforcingName: String? {
        if case .running(let session) = engine.state { return session.blockName }
        return armedDecision?.name
    }

    // MARK: - Menu

    func focusMenuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if case .running(let session) = engine.state {
            let left = Int((engine.remaining(now: Date()) ?? 0) / 60)
            let banked = Int(session.activeSeconds / 60)
            let origin = session.origin == .scheduled ? "scheduled" : "block"
            let running = NSMenuItem(
                title: "\(session.blockName) · \(left)m left · \(banked)m focused (\(origin))",
                action: nil, keyEquivalent: "")
            running.isEnabled = false
            items.append(running)

            let stop = NSMenuItem(title: "End block early…",
                                  action: #selector(menuStopBlock), keyEquivalent: "")
            stop.target = self
            items.append(stop)
        } else {
            // A guardrail enforces without opening a session, so it would
            // otherwise be invisible here — and invisible enforcement is exactly
            // what this project says it must never ship.
            if let decision = armedDecision {
                let guardrail = NSMenuItem(title: "Guarding · \(decision.name)",
                                           action: nil, keyEquivalent: "")
                guardrail.isEnabled = false
                items.append(guardrail)

                let letThrough = NSMenuItem(title: "Let me through for 5 minutes",
                                            action: #selector(menuStopBlock), keyEquivalent: "")
                letThrough.target = self
                items.append(letThrough)
            }

            let header = NSMenuItem(title: "Start a block", action: nil, keyEquivalent: "")
            header.isEnabled = false
            items.append(header)

            for block in blockStore.load() {
                let item = NSMenuItem(title: "  \(block.name) · \(block.durationMinutes)m",
                                      action: #selector(menuStartBlock(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = block.id.uuidString
                items.append(item)
            }
        }
        return items
    }

    @objc func menuStartBlock(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let id = UUID(uuidString: idString),
              let block = blockStore.load().first(where: { $0.id == id }) else { return }
        startBlock(block)
    }

    @objc func menuStopBlock() {
        stopBlockWithConfirmation()
    }

    // MARK: - Session lifecycle

    func startBlock(_ block: Block) {
        let now = Date()
        // A manual block outranks whatever the schedule had armed, so take the
        // schedule's session down first rather than colliding with it.
        if case .running = engine.state, let record = engine.endScheduled(now: now) {
            finishSession(record)
        }
        guard let session = try? engine.start(block, now: now) else { return }
        armedDecision = nil
        sessionLog.saveActive(session)
        armEnforcement(block: block, name: block.name, endsAt: session.endsAt)
    }

    /// Ending early costs a tree, so it asks first.
    func stopBlockWithConfirmation() {
        if case .running(let session) = engine.state {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "End “\(session.blockName)” early?"
            alert.informativeText = session.origin == .scheduled
                ? "This session will be recorded as a failure, and the rule will stay off for five minutes."
                : "This session will be recorded as a failure."
            alert.addButton(withTitle: "End block")
            alert.addButton(withTitle: "Keep going")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            stopBlock(confirmed: true)
            return
        }
        // A guardrail with no session: nothing to record, so nothing to confirm.
        guard armedDecision != nil else { return }
        stopBlock(confirmed: true)
    }

    /// The cover's free exit: puts the blocked app away and returns to the work.
    /// The block keeps running, so opening that app again raises the cover again.
    func backToWork() {
        intervention.hide()
        if let coveredBundleID {
            NSRunningApplication.runningApplications(withBundleIdentifier: coveredBundleID)
                .forEach { $0.hide() }
        }
        coveredBundleID = nil
        appWatcher.workApp?.activate(options: [.activateIgnoringOtherApps])
    }

    /// The overlay calls this directly: the page has already asked once, and a
    /// dialog on top of a full-screen cover would be the trap this feature must
    /// never build.
    func stopBlock(confirmed: Bool) {
        guard confirmed else { return }
        let suppressing = armedDecision?.ruleIDs ?? []

        if let record = engine.stop(now: Date()) {
            finishSession(record)
        } else {
            // No session, but enforcement may still be on — an ambient guardrail
            // arms the watchers without opening one. The overlay's exit is a
            // safety promise, not a session control: if this returned early here
            // the full-screen cover would never come down and the user would be
            // trapped behind it. Every exit must land somewhere that dismisses.
            disarmEnforcement()
            intervention.hide()
        }

        // Without this the next tick re-arms the same still-open window, and the
        // user pays a tree every fifteen seconds for the rest of the morning.
        // It doubles as the "let me through for a moment" release valve.
        if !suppressing.isEmpty {
            suppressedRuleIDs = suppressing
            suppressedUntil = Date().addingTimeInterval(Self.suppressionSeconds)
        }
    }

    /// Driven by the panel's existing 15s tick.
    func tickSession() {
        if let record = engine.tick(now: Date()) {
            finishSession(record)
        }
    }

    /// One presence observation, folded into whatever is running.
    ///
    /// Sampling every fifteen seconds against a three-minute threshold means the
    /// accumulator keeps paying for up to three minutes after somebody walks away.
    /// The rewind on the crossing tick — and only on the crossing tick — takes
    /// back exactly that over-credit.
    func samplePresence() {
        let present = presence.isPresent
        defer { wasPresent = present }
        guard case .running = engine.state else { return }
        engine.samplePresence(now: Date(), present: present)
        if wasPresent, !present {
            engine.rewindPresence(by: presence.idleSeconds)
        }
        if case .running(let session) = engine.state {
            sessionLog.saveActive(session)
            // The overlay can sit on screen for the whole window, so keep its
            // numbers anchored rather than letting it extrapolate for an hour.
            intervention.refresh(session: session, paused: !present)
        }
    }

    func finishSession(_ record: SessionRecord) {
        sessionLog.append(record)
        sessionLog.saveActive(nil)
        // So the tree appears in the forest the moment the session ends, rather
        // than the next time something else happens to rebuild the props.
        forestCache = nil
        timeMapWindow.pushProps()
        disarmEnforcement()
    }

    /// A session left on disk means the app was not running to finish it.
    func recoverOrphanedSession() {
        // Belt and braces with the launch ordering: never "recover" a session
        // the live engine is running right now — that file is ours, not a corpse.
        guard case .idle = engine.state else { return }
        guard let orphan = sessionLog.loadActive() else { return }
        var recovery = SessionEngine(state: .running(orphan))
        if let record = recovery.recoverOrphan(now: Date()) {
            sessionLog.append(record)
        }
        sessionLog.saveActive(nil)
    }

    // MARK: - Scheduled rules

    /// Five minutes. Long enough to look something up and get back, short enough
    /// that it is not a way to switch the rule off for the morning.
    static var suppressionSeconds: TimeInterval { 5 * 60 }

    /// Brings enforcement in line with the schedule. Called from the 15s tick,
    /// after `tickSession()` so a window that just closed chains straight into the
    /// next one within a single tick.
    func reconcile(now: Date = Date()) {
        let decision = ScheduleArmer.decide(rules: cachedSiteRules, now: now)

        // A manually started block always wins while it runs. It has an end time
        // the user chose and an "ending early costs a tree" contract; swapping it
        // out because a window opened would break a promise the UI already made.
        // The schedule re-arms on the next tick after it ends, if its window is
        // still open.
        if case .running(let session) = engine.state, session.origin == .manual { return }

        if case .running = engine.state {
            if let decision, decision == armedDecision { return }
            // The composition changed mid-window. Not a failure — nobody bailed.
            if let record = engine.endScheduled(now: now) { finishSession(record) }
        }

        guard let decision else { disarmEnforcement(); return }
        guard !isSuppressed(decision, now: now) else { disarmEnforcement(); return }
        guard decision != armedDecision else { return }

        armedDecision = decision
        armEnforcement(block: decision.block, name: decision.name, endsAt: decision.endsAt)

        // A guardrail enforces but is not an achievement, so it opens no session
        // and grows no tree. Without this an outside-activated rule would log a
        // day-long "completed" session every single day.
        guard decision.tracksFocus else { return }
        if let session = try? engine.start(decision.block, now: now,
                                           endsAt: decision.endsAt, origin: .scheduled) {
            sessionLog.saveActive(session)
        }
    }

    private func isSuppressed(_ decision: ArmDecision, now: Date) -> Bool {
        guard let until = suppressedUntil else { return false }
        guard now < until else {
            suppressedUntil = nil
            suppressedRuleIDs = []
            return false
        }
        // Only the rules the user walked away from. A different rule opening its
        // window in the meantime still arms normally.
        return decision.ruleIDs == suppressedRuleIDs
    }

    /// The one place the watchers are armed, manual and scheduled alike, so there
    /// is never a question of which of two paths last had its say.
    private func armEnforcement(block: Block, name: String, endsAt: Date) {
        appWatcher.arm(with: block)
        if let page = Bundle.main.url(forResource: "block", withExtension: "html") {
            browserWatchers.arm(with: block, blockPageURL: page, blockName: name, endsAt: endsAt)
        } else {
            NSLog("TimepassPanel: block.html missing from bundle — site blocking is off")
        }
    }

    private func disarmEnforcement() {
        armedDecision = nil
        appWatcher.disarm()
        browserWatchers.disarm()
        intervention.hide()
    }

    func reloadSiteRules() {
        let loaded = siteRuleStore.load()
        // The watcher covers the whole App Support directory, and active.json is
        // rewritten there every fifteen seconds while a session runs — so most of
        // these wakeups are not about rules at all. Only a real change is worth
        // two JS pushes and a reconcile.
        guard loaded != cachedSiteRules else { return }
        cachedSiteRules = loaded
        pushSiteRules()
        reconcile()
    }

    // MARK: - Interventions

    /// Nothing may follow `show(_:endsAt:)` here. It can call its `onStop`
    /// synchronously when `block.html` is missing, which re-enters this object
    /// and ends the session — any bookkeeping after the call would run against
    /// already-torn-down state.
    func raiseIntervention(trigger bundleID: String? = nil) {
        coveredBundleID = bundleID
        // The cover must say WHAT it blocked, or it reads as the screen breaking.
        // The watcher hands us a bundle id; the human name is what the page shows.
        let trigger = bundleID.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0)
                .first?.localizedName ?? $0.components(separatedBy: ".").last
        }
        if case .running(let session) = engine.state {
            intervention.show(blockName: session.blockName,
                              endsAt: session.endsAt,
                              startedAt: session.startedAt,
                              activeSeconds: session.activeSeconds,
                              requiredSeconds: session.endsAt.timeIntervalSince(session.startedAt),
                              paused: !presence.isPresent, endingFails: true,
                              trigger: trigger)
            return
        }
        // A guardrail arms the app watcher without opening a session. Without this
        // fallback the overlay would never appear for one, and app blocking would
        // be silently off while the menu claimed it was guarding.
        guard let decision = armedDecision else { return }
        intervention.show(blockName: decision.name, endsAt: decision.endsAt, trigger: trigger)
    }

    /// Must say so plainly. Silently doing nothing would be worse than not
    /// offering it at all.
    func reportAutomationDenied(_ targets: [BrowserTarget]) {
        guard !targets.isEmpty else { return }
        let names = targets.map(\.appName)
        let list = names.count == 1
            ? names[0]
            : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = names.count == 1
            ? "Website blocking is off in \(list)"
            : "Website blocking is off in \(list)"
        alert.informativeText = """
        Timepass Panel needs Automation access to \(list) to redirect blocked sites. \
        Blocking in your other browsers, and in apps, is still working.

        Turn it on in System Settings → Privacy & Security → Automation → Timepass Panel.
        """
        alert.runModal()
    }
}
