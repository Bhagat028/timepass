import Foundation

/// The Day and Week pages, from the days the app already saved.
///
/// Clock positions are minutes from local midnight. Lengths are seconds.
/// A week starts on Monday. Nothing here reads a file: the caller hands in
/// days it has already loaded.
public enum Dashboard {
    /// Distraction, whatever its topic, is "distraction". A planned break is "break".
    /// Work in Coding is "coding". Work in AI tools, Learning, or News & reading is "research".
    /// Work in Writing & planning or Design is "writing". Work in Messages & email or Meetings
    /// is "communication". Personal, unsorted, and every other topic are "other".
    public static func kind(of activity: ActivityKind, about topic: Topic) -> String {
        switch activity {
        case .distraction: return "distraction"
        case .planned: return "break"
        case .work:
            switch topic {
            case .coding: return "coding"
            case .ai, .learning, .news: return "research"
            case .writing, .design: return "writing"
            case .messages, .meetings: return "communication"
            default: return "other"
            }
        case .personal, .unsorted: return "other"
        }
    }

    /// `view` is "week" or "day". A date that is not a real day is read as `today`.
    /// `saved` is every day that has a file, oldest first; a day counts once it holds time.
    public static func reply(
        view: String, on date: String, today: String, now: Date,
        calendar: Calendar = .current,
        load: (String) -> ActivityDay,
        plan: (String) -> [PlannedTask],
        saved: [String],
        kinds: ActivityKinds,
        topic: (String) -> Topic
    ) -> String {
        let asked = canonical(date, calendar) ?? canonical(today, calendar) ?? today
        var cache: [String: ActivityDay] = [:]
        func day(_ key: String) -> ActivityDay {
            if let found = cache[key] { return found }
            let loaded = load(key)
            cache[key] = loaded
            return loaded
        }
        var keys = saved.filter { canonical($0, calendar) != nil }.sorted()
        if !keys.contains(today), tracked(day(today), kinds: kinds, topic: topic, calendar: calendar) > 0 {
            keys.append(today)
            keys.sort()
        }
        let earliest = keys.first { tracked(day($0), kinds: kinds, topic: topic, calendar: calendar) > 0 }
        let latest = keys.reversed().first { tracked(day($0), kinds: kinds, topic: topic, calendar: calendar) > 0 }
        if view == "week" {
            return json(
                week(
                    asked, today: today, now: now, calendar: calendar, day: day, earliest: earliest, latest: latest,
                    kinds: kinds, topic: topic))
        }
        return json(
            oneDay(
                asked, today: today, now: now, calendar: calendar, day: day(asked), plan: plan(asked),
                earliest: earliest, latest: latest, kinds: kinds, topic: topic))
    }

    // MARK: - Day

    /// Deep work is the app's own notion: 25 minutes or more of coding, design, writing,
    /// learning or AI tools, holding four fifths of its span. Two minutes of distraction,
    /// two minutes of anything else, or five minutes away ends it, and a planner is not
    /// that work. What is left of work is shallow. Drifted is every distraction. Break is
    /// a planned break. Personal and unsorted time is in none of the four; it shows as "other".
    private static func oneDay(
        _ key: String, today: String, now: Date, calendar: Calendar,
        day: ActivityDay, plan: [PlannedTask], earliest: String?, latest: String?,
        kinds: ActivityKinds, topic: (String) -> Topic
    ) -> [String: Any] {
        let facts = measure(day, kinds: kinds, topic: topic, calendar: calendar)
        let tasks = tasks(plan, on: key, today: today, now: now, calendar: calendar, spans: facts.spans)
        let drifts = drifts(in: facts.spans, plan: plan)
        return [
            "view": "day",
            "day": [
                "date": key, "today": key == today,
                "earliest": box(earliest), "latest": box(latest),
                "blocks": facts.blocks,
                "plan": tasks,
                "totals": [
                    "deep": whole(facts.deep), "shallow": whole(max(0, facts.work - facts.deep)),
                    "drifted": whole(facts.drifted), "break": whole(facts.breakSeconds),
                ],
                "drifts": drifts.map(driftJSON),
                "pattern": pattern(drifts),
            ] as [String: Any],
        ]
    }

    /// A drift is distraction of a minute or more. Glancing away for under a minute
    /// does not split one. "during" begins inside a task. "after" begins within ten
    /// minutes of a task ending — long enough that the minute after still counts, not so
    /// long that the next hour does. Anything else is "none".
    private static func drifts(in spans: [Span], plan: [PlannedTask]) -> [Drift] {
        var found: [Drift] = []
        var start = 0.0, end = 0.0, seconds = 0.0
        var places: [String: (Place, Double)] = [:]
        var open = false
        func close() {
            guard open, seconds >= 60 else { open = false; places = [:]; return }
            let place =
                places.max { $0.value.1 < $1.value.1 }?.value.0
                ?? Place(name: "Something", app: nil, site: nil)
            let minute = Int(start / 60)
            let (when, task) = near(minute, plan)
            found.append(
                Drift(
                    start: minute, seconds: whole(seconds), place: place, when: when, task: task,
                    from: start, to: end))
            open = false
            places = [:]
        }
        for span in spans where span.activity == .distraction {
            if open, span.start - end > 60 { close() }
            if !open { start = span.start; seconds = 0; places = [:]; open = true }
            seconds += span.seconds
            let id = span.place.id
            places[id] = (span.place, (places[id]?.1 ?? 0) + span.seconds)
            end = span.end
        }
        close()
        return found
    }

    private static func near(_ minute: Int, _ plan: [PlannedTask]) -> (String, String?) {
        let open = plan.filter { minute >= $0.start && minute < $0.end }
        if let task = open.max(by: { $0.start < $1.start }) { return ("during", task.name) }
        let after = plan.filter { minute >= $0.end && minute <= $0.end + 10 }
        if let task = after.max(by: { $0.end < $1.end }) { return ("after", task.name) }
        return ("none", nil)
    }

    private static func pattern(_ drifts: [Drift]) -> [String: Any] {
        let times = drifts.count
        let longest = drifts.max { $0.seconds < $1.seconds }
        let after = drifts.filter { $0.when == "after" }.count
        let during = drifts.filter { $0.when == "during" }.count
        let word = times == 1 ? "drift" : "drifts"
        let usual: String?
        let line: String?
        if after > during {
            usual = "At a task change"
            line = "\(after) of \(times) \(word) started right when one task ended."
        } else if during > after {
            usual = "In the middle of a task"
            line = "\(during) of \(times) \(word) started in the middle of a task."
        } else {
            usual = nil
            line = nil
        }
        let peak: Any
        if let longest {
            peak = ["place": placeJSON(longest.place), "seconds": longest.seconds] as [String: Any]
        } else {
            peak = NSNull()
        }
        return ["times": times, "longest": peak, "usual": box(usual), "line": box(line)]
    }

    /// "short" is a task that has ended, was not ticked off, and came out at least ten
    /// minutes under the plan. Ten minutes is the gap that still shows on the day; a
    /// minute either way does not flip it. "did" is the work inside the window, or the
    /// planned break when the task itself is a break. A ticked task the Mac never saw
    /// counts as the time that was asked for.
    private static func tasks(
        _ plan: [PlannedTask], on key: String, today: String, now: Date,
        calendar: Calendar, spans: [Span]
    ) -> [[String: Any]] {
        let clock = key < today ? 24 * 60 : key > today ? -1 : minute(now, calendar)
        var used: Set<String> = []
        return plan.filter { $0.end > $0.start }.sorted { $0.start < $1.start }.map { task in
            let from = Double(task.start) * 60, to = Double(task.end) * 60
            var counts: [String: Double] = [:]
            var work = 0.0, rested = 0.0
            for span in spans {
                let shared = overlap(span, from, to)
                guard shared > 0 else { continue }
                if span.activity == .work { work += shared }
                if span.activity == .planned { rested += shared }
                guard span.activity != .distraction else { continue }
                counts[kind(of: span.activity, about: span.topic), default: 0] += shared
            }
            let kind =
                counts.max { $0.value < $1.value }?.key
                ?? (restNames.contains(task.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ? "break" : "other")
            let said = (task.end - task.start) * 60
            var did = whole(kind == "break" ? rested : work)
            if task.done, did == 0 { did = said }
            let state: String
            if task.done {
                state = "done"
            } else if clock < task.start {
                state = "later"
            } else if clock < task.end {
                state = "now"
            } else if did + 600 <= said {
                state = "short"
            } else {
                state = "done"
            }
            var id = "\(key)#\(task.start)#\(task.end)"
            if used.contains(id) { id += "#\(used.count)" }
            used.insert(id)
            return [
                "id": id, "name": task.name, "start": task.start, "end": task.end,
                "kind": kind, "state": state, "said": said, "did": did,
            ]
        }
    }

    /// A context shift is a change from one kind of work to another, between stretches
    /// that each lasted a minute or more. A break or a distraction is not work, so it
    /// neither causes a shift nor stops the next piece of work from being the next stretch.
    private static func shifts(in spans: [Span]) -> Int {
        let solid = runs(in: spans)
        return zip(solid, solid.dropFirst()).reduce(0) { $0 + ($1.0.kind == $1.1.kind ? 0 : 1) }
    }

    /// Work as it ran: stretches of one kind, joined across pauses of under a minute,
    /// and kept when they lasted a minute or more.
    private static func runs(in spans: [Span]) -> [(kind: String, start: Double, end: Double)] {
        var runs: [(kind: String, start: Double, end: Double)] = []
        for span in spans where span.activity == .work {
            let kind = kind(of: span.activity, about: span.topic)
            if let last = runs.last, last.kind == kind, span.start - last.end < 60 {
                runs[runs.count - 1].end = max(last.end, span.end)
            } else {
                runs.append((kind, span.start, span.end))
            }
        }
        return runs.filter { $0.end - $0.start >= 60 }
    }

    /// What a week holds beyond its totals: how long work lasts before it changes, what
    /// it changes to, what pulls away, from what, and how long until work is back.
    /// Everything is counted from the same runs and drifts as the totals, so it agrees with them.
    private static func detail(_ facts: [Measured], keys: [String]) -> [String: Any] {
        var lengths: [Double] = [], away: [Double] = []
        var longest: (seconds: Double, kind: String, date: String, start: Int)?
        var pairs: [String: Int] = [:], before: [String: Int] = [:]
        var hours: [Int: (shifts: Int, drifts: Int)] = [:]
        var pulls: [String: (place: Place, times: Int, seconds: Int)] = [:]
        var firsts: [String: (place: Place, kind: String, days: Int)] = [:]
        var driftCount = 0, daysSeen = 0
        for (index, fact) in facts.enumerated() where !fact.spans.isEmpty {
            daysSeen += 1
            let solid = runs(in: fact.spans)
            for run in solid {
                let length = run.end - run.start
                lengths.append(length)
                if length > (longest?.seconds ?? 0) { longest = (length, run.kind, keys[index], Int(run.start / 60)) }
            }
            for (earlier, later) in zip(solid, solid.dropFirst()) where earlier.kind != later.kind {
                pairs[[earlier.kind, later.kind].sorted().joined(separator: "|"), default: 0] += 1
                hours[min(23, Int(later.start / 3600)), default: (0, 0)].shifts += 1
            }
            for drift in fact.drifts {
                driftCount += 1
                hours[min(23, Int(drift.from / 3600)), default: (0, 0)].drifts += 1
                var kept = pulls[drift.place.id] ?? (drift.place, 0, 0)
                kept.times += 1
                kept.seconds += drift.seconds
                pulls[drift.place.id] = kept
                // What was in front in the two minutes before it began.
                if let last = fact.spans.last(where: { $0.activity == .work && $0.end <= drift.from + 1 }),
                    drift.from - last.end <= 120
                {
                    before[kind(of: last.activity, about: last.topic), default: 0] += 1
                }
                // Back means work that lasted, not a glance at it.
                if let back = solid.first(where: { $0.start >= drift.to - 1 }) { away.append(back.start - drift.from) }
            }
            // The first thing that held for a minute.
            if let first = fact.spans.first(where: { $0.seconds >= 60 }) {
                var kept = firsts[first.place.id] ?? (first.place, kind(of: first.activity, about: first.topic), 0)
                kept.days += 1
                firsts[first.place.id] = kept
            }
        }
        func median(_ values: [Double]) -> Any {
            guard !values.isEmpty else { return NSNull() }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return whole(sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2)
        }
        let first = firsts.values.max { ($0.days, $1.place.name) < ($1.days, $0.place.name) }
        return [
            "stay": median(lengths),
            "longest": longest.map {
                ["seconds": whole($0.seconds), "kind": $0.kind, "date": $0.date, "start": $0.start] as [String: Any]
            } as Any? ?? NSNull(),
            "pairs": pairs.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(3).map { pair -> [String: Any] in
                let kinds = pair.key.split(separator: "|").map(String.init)
                return ["a": kinds.first ?? "", "b": kinds.last ?? "", "times": pair.value]
            },
            "drifts": driftCount,
            "pulls": pulls.values.sorted { ($1.times, $1.seconds, $0.place.name) < ($0.times, $0.seconds, $1.place.name) }
                .prefix(3).map { ["place": placeJSON($0.place), "times": $0.times, "seconds": $0.seconds] as [String: Any] },
            "from": before.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(3)
                .map { ["kind": $0.key, "times": $0.value] as [String: Any] },
            "back": median(away),
            "hours": hours.sorted { $0.key < $1.key }
                .map { ["hour": $0.key, "shifts": $0.value.shifts, "drifts": $0.value.drifts] as [String: Any] },
            // Once is chance. Twice is the start of a habit.
            "first": first.flatMap { top -> [String: Any]? in
                top.days >= 2 ? ["place": placeJSON(top.place), "kind": top.kind, "days": top.days, "of": daysSeen] : nil
            } as Any? ?? NSNull(),
        ]
    }

    // MARK: - Week

    private static func week(
        _ key: String, today: String, now: Date, calendar: Calendar,
        day: (String) -> ActivityDay, earliest: String?, latest: String?,
        kinds: ActivityKinds, topic: (String) -> Topic
    ) -> [String: Any] {
        guard let monday = monday(of: key, calendar: calendar),
            let previous = calendar.date(byAdding: .day, value: -7, to: monday)
        else {
            return oneDay(
                key, today: today, now: now, calendar: calendar, day: day(key), plan: [],
                earliest: earliest, latest: latest, kinds: kinds, topic: topic)
        }
        let keys = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
            .map { ActivityTracker.dayKey($0, calendar: calendar) }
        let beforeKeys = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: previous) }
            .map { ActivityTracker.dayKey($0, calendar: calendar) }
        guard keys.count == 7, beforeKeys.count == 7 else {
            return oneDay(
                key, today: today, now: now, calendar: calendar, day: day(key), plan: [],
                earliest: earliest, latest: latest, kinds: kinds, topic: topic)
        }
        let facts = keys.map { measure(day($0), kinds: kinds, topic: topic, calendar: calendar) }
        // A week that is still going is held against the same days and hour of the last one:
        // on a Wednesday afternoon, last week up to its Wednesday afternoon. A whole week
        // against half of one would show less of everything.
        let reached = keys.firstIndex(of: today)
        let earlier = beforeKeys.enumerated().map { index, key -> Measured in
            guard let reached else { return measure(day(key), kinds: kinds, topic: topic, calendar: calendar) }
            if index > reached { return Measured(spans: [], blocks: []) }
            return measure(
                day(key), kinds: kinds, topic: topic, calendar: calendar,
                until: index == reached ? clockSecond(now, calendar) : nil)
        }
        let beforeSeconds = earlier.reduce(0) { $0 + $1.tracked }
        var kindSeconds: [String: Double] = [:]
        var places: [String: (place: Place, kind: String, seconds: Double)] = [:]
        for fact in facts {
            for (kind, seconds) in fact.byKind { kindSeconds[kind, default: 0] += seconds }
            for (id, entry) in fact.places {
                var kept = places[id] ?? (entry.place, entry.kind, 0)
                kept.seconds += entry.seconds
                kept.place = entry.place
                places[id] = kept
            }
        }
        var beforePlaces: [String: Double] = [:], beforeKinds: [String: Double] = [:]
        if beforeSeconds > 0 {
            for fact in earlier {
                for (id, entry) in fact.places { beforePlaces[id, default: 0] += entry.seconds }
                for (kind, seconds) in fact.byKind { beforeKinds[kind, default: 0] += seconds }
            }
        }
        let rows: [(shifts: Int, distractions: Int)] = facts.map { ($0.shifts, $0.drifts.count) }
        let listed = places.values.filter { $0.seconds >= 60 }.sorted {
            if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
            return $0.place.name < $1.place.name
        }
        let kindRows = kindSeconds.filter { $0.value > 0 }
            .map { (kind: $0.key, seconds: whole($0.value)) }
            .sorted { a, b in
                if a.seconds != b.seconds { return a.seconds > b.seconds }
                return a.kind < b.kind
            }
            .map { row -> [String: Any] in
                // The same kind the week before, where there was a week before.
                let was: Any = beforeSeconds > 0 ? whole(beforeKinds[row.kind] ?? 0) : NSNull()
                return ["kind": row.kind, "seconds": row.seconds, "before": was]
            }
        let before: Any
        if beforeSeconds > 0 { before = whole(beforeSeconds) } else { before = NSNull() }
        return [
            "view": "week",
            "week": [
                "start": keys[0], "end": keys[6],
                "earliest": box(earliest), "latest": box(latest),
                "total": whole(facts.reduce(0) { $0 + $1.tracked }),
                "before": before,
                "sofar": reached != nil,
                "kinds": kindRows,
                "days": zip(keys.indices, facts).map { index, fact in
                    [
                        "date": keys[index], "label": shortLabels[index], "blocks": fact.blocks,
                        "shifts": fact.shifts, "distractions": fact.drifts.count,
                    ] as [String: Any]
                },
                "note": box(note(rows)),
                "detail": detail(facts, keys: keys),
                "places": listed.map { entry -> [String: Any] in
                    let id = "\(entry.place.id)|\(entry.kind)"
                    let change: Any
                    if beforeSeconds > 0 { change = whole(entry.seconds - (beforePlaces[id] ?? 0)) } else { change = NSNull() }
                    return ["place": placeJSON(entry.place), "kind": entry.kind, "seconds": whole(entry.seconds), "change": change]
                },
            ] as [String: Any],
        ]
    }

    /// The day with the most interruptions. A tie goes to the one with more shifts, then the earlier day.
    private static func note(_ days: [(shifts: Int, distractions: Int)]) -> String? {
        var best: (index: Int, score: Int, shifts: Int)?
        for (index, day) in days.enumerated() {
            let score = day.shifts + day.distractions
            guard score > 0 else { continue }
            if let best, score < best.score || (score == best.score && day.shifts <= best.shifts) { continue }
            best = (index, score, day.shifts)
        }
        guard let best else { return nil }
        let day = days[best.index]
        let shifts = day.shifts == 1 ? "1 change of work type" : "\(day.shifts) changes of work type"
        let drifts = day.distractions == 1 ? "1 distraction" : "\(day.distractions) distractions"
        return "\(longLabels[best.index]) had the most interruptions, with \(shifts) and \(drifts)."
    }

    // MARK: - Measuring one day

    private struct Span {
        var key: String
        var activity: ActivityKind
        var topic: Topic
        var start: Double
        var end: Double
        var seconds: Double
        var place: Place
    }

    private struct Place {
        var name: String
        var app: String?
        var site: String?
        var id: String { app.map { "app:\($0)" } ?? site.map { "site:\($0)" } ?? name }
        func same(_ other: Place) -> Bool { app == other.app && site == other.site }
    }

    private struct Drift {
        var start: Int
        var seconds: Int
        var place: Place
        var when: String
        var task: String?
        /// The same drift to the second, for what came right before it and right after.
        var from = 0.0
        var to = 0.0
    }

    private struct Measured {
        var spans: [Span]
        var blocks: [[String: Any]]
        var deep = 0.0
        var work = 0.0
        var drifted = 0.0
        var breakSeconds = 0.0
        var byKind: [String: Double] = [:]
        var places: [String: (place: Place, kind: String, seconds: Double)] = [:]
        var drifts: [Drift] = []
        var shifts = 0
        var tracked = 0.0
    }

    /// `until` leaves out what came after that second of the day. A day saved without
    /// a timeline has no hours to cut at and is counted whole.
    private static func measure(
        _ day: ActivityDay, kinds: ActivityKinds, topic: (String) -> Topic,
        calendar: Calendar, until: Double? = nil
    ) -> Measured {
        var spans = makeSpans(day, kinds: kinds, topic: topic, calendar: calendar)
        if spans.isEmpty { return measureApps(day, kinds: kinds, topic: topic) }
        if let until {
            spans = spans.filter { $0.start < until }.map { span in
                guard span.end > until else { return span }
                var cut = span
                cut.seconds *= (until - span.start) / (span.end - span.start)
                cut.end = until
                return cut
            }
            if spans.isEmpty { return Measured(spans: [], blocks: []) }
        }
        var fact = Measured(spans: spans, blocks: blockJSON(blocks(from: spans)))
        fact.drifts = drifts(in: spans, plan: [])
        fact.shifts = shifts(in: spans)
        for span in spans {
            let kind = kind(of: span.activity, about: span.topic)
            fact.byKind[kind, default: 0] += span.seconds
            fact.tracked += span.seconds
            if span.activity == .work { fact.work += span.seconds }
            if span.activity == .distraction { fact.drifted += span.seconds }
            if span.activity == .planned { fact.breakSeconds += span.seconds }
            let id = "\(span.place.id)|\(kind)"
            var kept = fact.places[id] ?? (span.place, kind, 0)
            kept.seconds += span.seconds
            kept.place = span.place
            fact.places[id] = kept
        }
        fact.deep = deepSeconds(spans)
        // Drifts are filled again once the plan is known. The count does not need it;
        // the week uses that count, and the day replaces them.
        return fact
    }

    /// A day saved before the timeline existed still has totals, and no blocks.
    private static func measureApps(_ day: ActivityDay, kinds: ActivityKinds, topic: (String) -> Topic) -> Measured {
        var fact = Measured(spans: [], blocks: [])
        for (key, use) in day.apps {
            let activity = kinds.kind(of: key)
            let about = topic(key)
            let kind = kind(of: activity, about: about)
            fact.byKind[kind, default: 0] += use.seconds
            fact.tracked += use.seconds
            if activity == .work { fact.work += use.seconds }
            if activity == .distraction { fact.drifted += use.seconds }
            if activity == .planned { fact.breakSeconds += use.seconds }
            let place = place(for: key, name: use.name, topic: about)
            let id = "\(place.id)|\(kind)"
            var kept = fact.places[id] ?? (place, kind, 0)
            kept.seconds += use.seconds
            fact.places[id] = kept
        }
        return fact
    }

    private static func makeSpans(
        _ day: ActivityDay, kinds: ActivityKinds, topic: (String) -> Topic,
        calendar: Calendar
    ) -> [Span] {
        var spans: [Span] = []
        for segment in day.segments {
            let plain = ActivityDay.plainKey(segment.key)
            guard plain != ActivityDay.unsavedKey else { continue }
            let seconds = segment.end.timeIntervalSince(segment.start)
            let start = clockSecond(segment.start, calendar)
            let end = clockSecond(segment.end, calendar)
            guard seconds > 0, end > start else { continue }
            let about = topic(segment.key)
            let name = day.apps[segment.key]?.name ?? day.apps[plain]?.name ?? ""
            spans.append(
                Span(
                    key: segment.key, activity: kinds.kind(of: segment.key), topic: about,
                    start: start, end: end, seconds: seconds,
                    place: place(for: segment.key, name: name, topic: about)))
        }
        spans.sort { ($0.start, $0.end) < ($1.start, $1.end) }
        // A bad file must not draw two blocks at once. dropFirst stays empty when there is only one.
        for index in spans.indices.dropFirst() where spans[index].start < spans[index - 1].end {
            let clock = spans[index - 1].end - spans[index - 1].start
            spans[index - 1].end = spans[index].start
            if clock > 0 {
                spans[index - 1].seconds *= max(0, spans[index - 1].end - spans[index - 1].start) / clock
            }
        }
        return spans.filter { $0.end > $0.start && $0.seconds >= 1 }
    }

    /// Neighbours of the same kind and place are one block. A gap stays a gap.
    /// Minute rounding is clamped so a block never starts inside the one before it.
    private static func blocks(from spans: [Span]) -> [(start: Int, end: Int, kind: String, place: Place)] {
        var merged: [(start: Double, end: Double, kind: String, place: Place)] = []
        for span in spans {
            let kind = kind(of: span.activity, about: span.topic)
            if let last = merged.last, last.kind == kind, last.place.same(span.place), span.start - last.end < 1 {
                merged[merged.count - 1].end = max(last.end, span.end)
                merged[merged.count - 1].place = span.place
            } else {
                merged.append((span.start, span.end, kind, span.place))
            }
        }
        var out: [(start: Int, end: Int, kind: String, place: Place)] = []
        for piece in merged {
            var start = Int((piece.start / 60).rounded(.down))
            var end = Int((piece.end / 60).rounded(.up))
            if end <= start { end = start + 1 }
            start = max(0, start)
            end = min(24 * 60, end)
            if let last = out.last, start < last.end { start = last.end }
            guard end > start else { continue }
            if let last = out.last, last.end == start, last.kind == piece.kind, last.place.same(piece.place) {
                out[out.count - 1].end = end
            } else {
                out.append((start, end, piece.kind, piece.place))
            }
        }
        return out
    }

    private static let focusTopics: Set<Topic> = [.coding, .ai, .learning, .design, .writing]
    /// Planning the day is not the work being planned.
    private static let plannerKey = "com.leomehlig.today"
    private static let deepLeast = 25.0 * 60
    private static let deepLook = 2.0 * 60
    private static let deepAside = 2.0 * 60
    private static let deepAway = 5.0 * 60
    private static let restNames: Set<String> = ["lunch", "break", "walk", "coffee", "rest", "nap", "music"]
    private static let shortLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let longLabels = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    private static func deepSeconds(_ spans: [Span]) -> Double {
        func focus(_ span: Span) -> Bool {
            span.activity == .work && focusTopics.contains(span.topic) && ActivityDay.plainKey(span.key) != plannerKey
        }
        var chains: [[Span]] = []
        var open = false
        var other: [Span] = []
        for (index, span) in spans.enumerated() {
            if open, index > 0, span.start - spans[index - 1].end >= deepAway { open = false; other = [] }
            if focus(span) {
                if !open { chains.append([]); open = true }
                chains[chains.count - 1].append(span)
                other = []
            } else if open {
                other.append(span)
                let lost = other.filter { $0.activity == .distraction }.reduce(0) { $0 + $1.seconds }
                let rest = other.filter { $0.activity != .distraction }.reduce(0) { $0 + $1.seconds }
                if lost >= deepLook || rest >= deepAside { open = false; other = [] }
            }
        }
        return chains.reduce(0) { $0 + cutDeep($1) }
    }

    private static func cutDeep(_ list: [Span]) -> Double {
        guard !list.isEmpty else { return 0 }
        var until = [0.0]
        for span in list { until.append((until.last ?? 0) + span.seconds) }
        var best: (i: Int, j: Int, seconds: Double)?
        for i in list.indices {
            var j = list.count - 1
            while j >= i {
                let seconds = until[j + 1] - until[i]
                if seconds < deepLeast || (best != nil && seconds <= best!.seconds) { break }
                if seconds >= (list[j].end - list[i].start) * 0.8 { best = (i, j, seconds); break }
                j -= 1
            }
        }
        guard let best else { return 0 }
        return cutDeep(Array(list[..<best.i])) + best.seconds + cutDeep(Array(list[(best.j + 1)...]))
    }

    private static func overlap(_ span: Span, _ from: Double, _ to: Double) -> Double {
        let clock = span.end - span.start
        guard clock > 0 else { return 0 }
        let shared = max(0, min(span.end, to) - max(span.start, from))
        return span.seconds * shared / clock
    }

    private static func place(for key: String, name: String, topic: Topic) -> Place {
        let plain = ActivityDay.plainKey(key)
        var shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = " · \(topic.rawValue)"
        if shown.hasSuffix(suffix) { shown = String(shown.dropLast(suffix.count)) }
        if plain.hasPrefix("site:") {
            let host = String(plain.dropFirst(5))
            return Place(name: shown.isEmpty || shown == plain ? host : shown, app: nil, site: host)
        }
        if shown.isEmpty || shown == plain {
            shown = plain.split(separator: ".").last.map(String.init) ?? plain
        }
        return Place(name: shown, app: plain, site: nil)
    }

    private static func blockJSON(_ blocks: [(start: Int, end: Int, kind: String, place: Place)]) -> [[String: Any]] {
        blocks.map { ["start": $0.start, "end": $0.end, "kind": $0.kind, "place": placeJSON($0.place)] }
    }

    private static func driftJSON(_ drift: Drift) -> [String: Any] {
        [
            "start": drift.start, "seconds": drift.seconds, "place": placeJSON(drift.place),
            "when": drift.when, "task": box(drift.task),
        ]
    }

    private static func placeJSON(_ place: Place) -> [String: Any] {
        ["name": place.name, "app": box(place.app), "site": box(place.site)]
    }

    private static func tracked(
        _ day: ActivityDay, kinds: ActivityKinds, topic: (String) -> Topic,
        calendar: Calendar
    ) -> Double {
        measure(day, kinds: kinds, topic: topic, calendar: calendar).tracked
    }

    private static func whole(_ seconds: Double) -> Int { Int(seconds.rounded()) }

    private static func clockSecond(_ date: Date, _ calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double((c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0))
    }

    private static func minute(_ date: Date, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private static func monday(of key: String, calendar: Calendar) -> Date? {
        guard let day = date(key, calendar) else { return nil }
        let start = calendar.startOfDay(for: day)
        let back = (calendar.component(.weekday, from: start) + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: start)
    }

    private static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    /// nil unless `text` is that calendar's own `yyyy-MM-dd`.
    private static func canonical(_ text: String, _ calendar: Calendar) -> String? {
        let parts = text.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
            let date = calendar.date(from: DateComponents(year: y, month: m, day: d))
        else { return nil }
        let key = String(format: "%04d-%02d-%02d", y, m, d)
        return ActivityTracker.dayKey(date, calendar: calendar) == key ? key : nil
    }

    private static func box(_ value: String?) -> Any {
        if let value { return value }
        return NSNull()
    }

    private static func json(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "{\"view\":\"day\",\"day\":null}" }
        return String(decoding: data, as: UTF8.self)
    }
}
