import Foundation

/// Blocks live as JSON in Application Support rather than UserDefaults: they are
/// structured, user-edited data, and UserDefaults already carries the panel settings.
public struct BlockStore {
    private let directory: URL
    private var fileURL: URL { directory.appendingPathComponent("blocks.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/TimepassPanel`
    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("TimepassPanel", isDirectory: true)
    }

    public static var defaultBlocks: [Block] {
        [
            Block(name: "Learning",
                  durationMinutes: 45,
                  mode: .deny,
                  sites: [
                    SitePattern(host: "youtube.com", pathPrefix: "/shorts"),
                    SitePattern(host: "x.com"),
                    SitePattern(host: "reddit.com"),
                    SitePattern(host: "instagram.com"),
                  ],
                  blockedApps: ["com.apple.MobileSMS"]),
            Block(name: "Deep work",
                  durationMinutes: 90,
                  mode: .deny,
                  sites: [
                    SitePattern(host: "youtube.com"),
                    SitePattern(host: "x.com"),
                    SitePattern(host: "reddit.com"),
                    SitePattern(host: "news.ycombinator.com"),
                    SitePattern(host: "instagram.com"),
                  ],
                  blockedApps: ["com.apple.MobileSMS", "com.tinyspeck.slackmacgap"]),
        ]
    }

    /// Never throws and never returns empty: a missing or corrupt file falls back
    /// to defaults, because losing the file should not leave the menu unusable.
    public func load() -> [Block] {
        guard let data = try? Data(contentsOf: fileURL),
              let blocks = try? JSONDecoder().decode([Block].self, from: data),
              !blocks.isEmpty else {
            return Self.defaultBlocks
        }
        return blocks
    }

    public func save(_ blocks: [Block]) throws {
        try FileManager.default.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(blocks).write(to: fileURL, options: .atomic)
    }
}
