import Foundation
import FocusCore

func runLivePlaceTests() {
    print("\n-- what is in front, live --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
    let kinds = ActivityKinds(), linkedin = "site:linkedin.com", claude = "com.anthropic.claudefordesktop"

    /// The app's own routine: a look every fifteen seconds and one at every switch.
    func day(_ switches: [(at: Double, to: String)], until end: Double) -> (day: ActivityDay, late: Double) {
        var t = ActivityTracker(today: ActivityDay(day: "2026-12-15"), calendar: cal), place = LivePlace(), late = 0.0
        let looks = Set(stride(from: 0, through: end, by: 15)).union(switches.map(\.at)).sorted()
        for second in looks {
            let now = t0.addingTimeInterval(second), front = switches.last { $0.at <= second }!
            let filed = place.move(to: front.to, name: front.to, now: now)
            t.sample(now: now, present: true, idleSeconds: 0, bundleID: filed.key, name: filed.name)
            if place.current?.key == front.to {
                late = max(late, place.current!.since.timeIntervalSince(t0) - front.at)
            } else {
                late = .infinity
            }
        }
        return (t.today, late)
    }

    let two = day([(0, claude), (301, linkedin), (347, claude)], until: 600)
    equal(two.late, 0, "a switch shows at the look it causes, not at the next fifteen seconds")
    equal(two.day.apps[linkedin]?.seconds, 46, "and the record has the visit to the second")
    equal(two.day.apps[claude]?.seconds, 554, "with the rest where it belongs")
    equal(two.day.total, 600, "and nothing twice")

    let glance = day([(0, claude), (300, linkedin), (302, claude)], until: 600)
    equal(glance.late, 0, "a glance shows at once too")
    equal(glance.day.apps[linkedin]?.seconds, 2, "and is saved, however short")
    equal(glance.day.segments.count, 3, "as a visit of its own")
    equal(glance.day.total, 600, "with nothing counted twice")
    equal(glance.day.currentRun(of: .work, kinds: kinds, now: t0.addingTimeInterval(600)), 600, "but it does not end the run of work")
    equal(two.day.currentRun(of: .work, kinds: kinds, now: t0.addingTimeInterval(600)), 253, "46 seconds do")

    let onTick = day([(0, claude), (298, linkedin), (306, claude)], until: 600).day
    equal(onTick.apps[linkedin]?.seconds, 8, "also when the fifteen-second look falls inside the glance")

    let hops = day([(0, "site:reddit.com"), (120, "site:youtube.com"), (240, "site:reddit.com")], until: 360).day
    equal(hops.currentRun(of: .distraction, kinds: kinds, now: t0.addingTimeInterval(240)) >= 119, true, "runs still add up across sites")

    var place = LivePlace()
    _ = place.move(to: linkedin, name: "LinkedIn", now: t0)
    place.refile(as: .work)
    equal(place.current?.key, "site:linkedin.com#work", "an answer changes what is on now at once")
}
