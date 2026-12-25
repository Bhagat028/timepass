import Foundation

/// A named, reusable focus preset: how long, and what counts as a distraction.
public struct Block: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var durationMinutes: Int
    public var mode: BlockMode
    public var sites: [SitePattern]
    /// Bundle identifiers. Always a deny-list — see `appVerdict`.
    public var blockedApps: [String]

    public init(id: UUID = UUID(),
                name: String,
                durationMinutes: Int,
                mode: BlockMode,
                sites: [SitePattern],
                blockedApps: [String] = []) {
        self.id = id
        self.name = name
        self.durationMinutes = durationMinutes
        self.mode = mode
        self.sites = sites
        self.blockedApps = blockedApps
    }
}
