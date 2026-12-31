import Foundation

/// The app or site in front right now, and which page of it.
public struct LivePlace: Equatable {
    /// A visit shorter than this does not end the run of what it interrupted: passing
    /// through an app on the way to another is not a change of mind. It is saved all the same.
    public static let glance: TimeInterval = 10
    /// How long a new page may still show the name of the one before it.
    static let titleLag: TimeInterval = 3

    public struct Visit: Equatable {
        public fileprivate(set) var key: String
        public fileprivate(set) var name: String
        public let since: Date
        /// When it was last found in front.
        public fileprivate(set) var seen: Date
        /// The page's name, and since when it has been open. Its address only tells one
        /// page from the next, and is never saved.
        public fileprivate(set) var title: String?
        public fileprivate(set) var pageSince: Date
        fileprivate var address: String?
    }

    /// What the panel shows.
    public private(set) var current: Visit?
    /// What the time is filed under, which this app's own window is too.
    private var filing: Visit?

    public init() {}

    /// Notes what is in front, and says what the time up to `now` belongs to. `shown` is
    /// false for what the panel must not speak of: itself, and what is not saved.
    public mutating func move(
        to key: String, name: String, title: String? = nil, address: String? = nil,
        shown: Bool = true, now: Date
    ) -> Visit {
        let before = filing
        var next: Visit
        if var visit = before, visit.key == key {
            visit.name = name
            visit.seen = now
            next = visit
        } else {
            next = Visit(key: key, name: name, since: now, seen: now, pageSince: now)
        }
        let samePlace = before.map { ActivityDay.plainKey($0.key) == ActivityDay.plainKey(key) } ?? false
        if samePlace, let before, before.address == address {
            // The same page, judged differently or with a new name, is still one visit.
            next.pageSince = before.pageSince
            next.title = title ?? before.title
            if title != nil, title == stale, now.timeIntervalSince(before.pageSince) < Self.titleLag {
                next.title = nil
            } else {
                stale = nil
            }
        } else {
            next.pageSince = now
            stale = samePlace ? before?.title : nil
            next.title = title == stale ? nil : title
        }
        next.address = address
        filing = next
        if shown { current = next }
        guard var past = before else { return next }
        // A name that came late belongs to the page from its start.
        if samePlace, past.address == address { past.title = next.title }
        return past
    }

    /// The name of the page before, while the new one may still carry it.
    private var stale: String?

    /// The user said what this visit counts as.
    public mutating func refile(as kind: ActivityKind) {
        guard let old = current?.key else { return }
        let new = ActivityDay.judgedKey(ActivityDay.plainKey(old), kind)
        current?.key = new
        if filing?.key == old { filing?.key = new }
    }

    /// The user wants no name saved, or no more of it.
    public mutating func forgetTitle() { startAgain(now: filing?.seen ?? Date()); filing?.title = nil; current?.title = nil }

    /// Everything up to now was deleted: what goes on is a new visit.
    public mutating func startAgain(now: Date) {
        filing?.pageSince = now
        current?.pageSince = now
    }

    /// The panel has nothing to say about what is in front.
    public mutating func hide() { current = nil }
}
