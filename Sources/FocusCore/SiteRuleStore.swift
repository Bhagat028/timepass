import Foundation

/// What `load()` had to work with. `load()` itself collapses every failure into an
/// empty list, which is the right behaviour for enforcement and the wrong thing to
/// show a user: a blocker that has silently stopped blocking is this project's
/// worst failure mode, and a typo in the JSON looks exactly like "no rules yet".
public enum SiteRuleStoreStatus: Equatable {
    case missing
    case empty
    case loaded(count: Int)
    case unreadable(String)
}

/// Scheduled site rules, as JSON in Application Support beside `blocks.json`.
public struct SiteRuleStore {
    /// Public so the app layer can watch this path for external edits.
    public let fileURL: URL
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("siterules.json")
    }

    public static var defaultDirectory: URL { BlockStore.defaultDirectory }

    /// Never throws. A missing file, a corrupt file, and a deliberately empty list
    /// all read as no rules.
    ///
    /// Note what is NOT here: `BlockStore.load()` has a `!blocks.isEmpty` guard so
    /// the menu always has something to show. Copying that here would make an
    /// empty rule list impossible to express, and would mean a corrupt file starts
    /// enforcing something the user never asked for. Surprise enforcement is far
    /// worse than no enforcement, so failure means nothing is armed.
    public func load() -> [SiteRule] { read().rules }

    public func status() -> SiteRuleStoreStatus { read().status }

    public func save(_ rules: [SiteRule]) throws {
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(rules).write(to: fileURL, options: .atomic)
    }

    /// One read serving both public methods, so asking for the status does not
    /// parse the file a second time.
    private func read() -> (rules: [SiteRule], status: SiteRuleStoreStatus) {
        guard let data = try? Data(contentsOf: fileURL) else { return ([], .missing) }
        do {
            let rules = try JSONDecoder().decode([SiteRule].self, from: data)
            return (rules, rules.isEmpty ? .empty : .loaded(count: rules.count))
        } catch {
            return ([], .unreadable(error.localizedDescription))
        }
    }

    /// Offered from the menu when there are no rules yet — never seeded
    /// automatically, because arriving to find your browser restricted by rules you
    /// did not write would be alarming.
    public static var exampleRules: [SiteRule] {
        [
            SiteRule(name: "Learning",
                     window: RuleWindow(startMin: 6 * 60, endMin: 9 * 60, days: [1, 2, 3, 4, 5]),
                     activation: .insideWindow,
                     mode: .allow,
                     sites: ["arxiv.org", "github.com"],
                     blockedApps: ["com.apple.MobileSMS"]),
            SiteRule(name: "Social",
                     window: RuleWindow(startMin: 20 * 60, endMin: 21 * 60, days: Array(0...6)),
                     activation: .outsideWindow,
                     mode: .deny,
                     sites: ["x.com", "instagram.com", "reddit.com"]),
        ]
    }
}
