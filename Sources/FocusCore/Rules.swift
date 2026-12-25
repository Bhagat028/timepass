import Foundation

/// Lowercased, with a leading `www.` removed, so `WWW.YouTube.com` and
/// `youtube.com` compare equal.
public func normalizeHost(_ raw: String) -> String {
    var host = raw.lowercased()
    if host.hasPrefix("www.") { host.removeFirst(4) }
    return host
}

public enum BlockMode: String, Codable, Equatable {
    /// Everything is allowed except what matches.
    case deny
    /// Everything is blocked except what matches.
    case allow
}

public enum Verdict: Equatable {
    case allowed
    case blocked
}

/// A host, optionally narrowed to a path prefix. `youtube.com` covers the whole
/// site; `youtube.com/shorts` covers only that section.
public struct SitePattern: Codable, Equatable {
    public let host: String
    public let pathPrefix: String?

    public init(host: String, pathPrefix: String? = nil) {
        self.host = normalizeHost(host)
        self.pathPrefix = pathPrefix
    }

    /// Accepts `youtube.com`, `youtube.com/shorts`, `https://www.youtube.com/shorts`.
    /// Returns nil for anything with no host in it.
    public static func parse(_ raw: String) -> SitePattern? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }

        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
            break
        }

        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let host = normalizeHost(String(parts[0]))
        guard !host.isEmpty else { return nil }

        var path: String? = nil
        if parts.count > 1, !parts[1].isEmpty {
            path = "/" + parts[1]
        }
        return SitePattern(host: host, pathPrefix: path)
    }

    /// True when `host` is the pattern's host or a subdomain of it. The label
    /// boundary check is what stops `notyoutube.com` matching `youtube.com`.
    func matchesHost(_ candidate: String) -> Bool {
        if candidate == host { return true }
        return candidate.hasSuffix("." + host)
    }

    func matches(host candidate: String, path: String) -> Bool {
        guard matchesHost(candidate) else { return false }
        guard let prefix = pathPrefix else { return true }
        if path == prefix { return true }
        // Segment boundary, for the same reason matchesHost checks label
        // boundaries: /shorts must not match /shortsvideo.
        return path.hasPrefix(prefix.hasSuffix("/") ? prefix : prefix + "/")
    }
}

/// Decides whether a URL should be blocked under the given mode.
///
/// Only `http` and `https` are ever judged. Everything else — `file:` (which is
/// how block.html itself is served), `about:`, `data:`, an empty string from a
/// Safari window that isn't there — is exempt.
public func siteVerdict(urlString: String, mode: BlockMode, patterns: [SitePattern]) -> Verdict {
    guard let url = URL(string: urlString),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let rawHost = url.host else { return .allowed }

    let host = normalizeHost(rawHost)
    let path = url.path.isEmpty ? "/" : url.path
    let hit = patterns.contains { $0.matches(host: host, path: path) }

    switch mode {
    case .deny:  return hit ? .blocked : .allowed
    case .allow: return hit ? .allowed : .blocked
    }
}

/// This app's own bundle ID. Blocking ourselves would raise the overlay over
/// the overlay, so it is never a violation.
public let ownBundleID = "com.bhagat.timepasspanel"

/// Apps are always a deny-list, even when the block's site rules are an
/// allow-list. Inverting this would cover Finder, system dialogs, and this app.
public func appVerdict(bundleID: String, mode: BlockMode, blockedBundleIDs: [String]) -> Verdict {
    if bundleID == ownBundleID { return .allowed }
    return blockedBundleIDs.contains(bundleID) ? .blocked : .allowed
}
