import FocusCore

func runRulesTests() {
    print("\n-- site rules --")

    // Host normalization
    equal(normalizeHost("WWW.YouTube.com"), "youtube.com", "lowercases and strips www.")
    equal(normalizeHost("m.youtube.com"), "m.youtube.com", "leaves other subdomains alone")

    // Pattern parsing
    equal(
        SitePattern.parse("youtube.com"),
        SitePattern(host: "youtube.com", pathPrefix: nil), "bare host")
    equal(
        SitePattern.parse("youtube.com/shorts"),
        SitePattern(host: "youtube.com", pathPrefix: "/shorts"), "host with path")
    equal(
        SitePattern.parse("https://www.youtube.com/shorts"),
        SitePattern(host: "youtube.com", pathPrefix: "/shorts"), "scheme and www stripped")
    equal(SitePattern.parse(""), nil, "empty string is not a pattern")
    equal(SitePattern.parse("   "), nil, "whitespace is not a pattern")

    let yt = [SitePattern(host: "youtube.com", pathPrefix: nil)]

    // Deny mode
    equal(
        siteVerdict(urlString: "https://www.youtube.com/feed", mode: .deny, patterns: yt),
        .blocked, "deny: listed host is blocked")
    equal(
        siteVerdict(urlString: "https://m.youtube.com/watch?v=1", mode: .deny, patterns: yt),
        .blocked, "deny: subdomain of a listed host is blocked")
    equal(
        siteVerdict(urlString: "https://github.com/x", mode: .deny, patterns: yt),
        .allowed, "deny: unlisted host is allowed")

    // The bug this whole task exists to prevent
    equal(
        siteVerdict(urlString: "https://notyoutube.com/x", mode: .deny, patterns: yt),
        .allowed, "deny: suffix must land on a label boundary")

    // Path prefixes
    let shorts = [SitePattern(host: "youtube.com", pathPrefix: "/shorts")]
    equal(
        siteVerdict(urlString: "https://youtube.com/shorts/abc", mode: .deny, patterns: shorts),
        .blocked, "deny: matching path prefix is blocked")
    equal(
        siteVerdict(urlString: "https://youtube.com/watch?v=1", mode: .deny, patterns: shorts),
        .allowed, "deny: other paths on the same host are allowed")
    equal(
        siteVerdict(urlString: "https://youtube.com/shorts", mode: .deny, patterns: shorts),
        .blocked, "deny: exact path prefix is blocked")
    equal(
        siteVerdict(urlString: "https://youtube.com/shortsvideo", mode: .deny, patterns: shorts),
        .allowed, "deny: path prefix must land on a segment boundary")
    equal(
        siteVerdict(urlString: "https://youtube.com/shorts-extra", mode: .deny, patterns: shorts),
        .allowed, "deny: path prefix must not match a longer segment")

    // Allow mode
    let docs = [SitePattern(host: "github.com", pathPrefix: nil)]
    equal(
        siteVerdict(urlString: "https://github.com/x", mode: .allow, patterns: docs),
        .allowed, "allow: listed host is allowed")
    equal(
        siteVerdict(urlString: "https://youtube.com/", mode: .allow, patterns: docs),
        .blocked, "allow: anything unlisted is blocked")

    // Scheme exemptions — load-bearing. block.html is served over file://, so
    // without this allow mode redirects the block page to itself forever.
    for scheme in [
        "file:///Applications/T.app/Contents/Resources/block.html",
        "about:blank", "data:text/html,hi",
    ] {
        equal(
            siteVerdict(urlString: scheme, mode: .allow, patterns: docs),
            .allowed, "allow: non-web scheme is exempt — \(scheme.prefix(12))")
    }
    equal(
        siteVerdict(urlString: "", mode: .allow, patterns: docs),
        .allowed, "allow: empty URL is exempt (Safari with no window)")
    equal(
        siteVerdict(urlString: "not a url", mode: .allow, patterns: docs),
        .allowed, "allow: unparseable URL is exempt")

    print("\n-- app rules --")

    let blockedApps = ["com.apple.MobileSMS", "com.tinyspeck.slackmacgap"]

    equal(
        appVerdict(bundleID: "com.apple.MobileSMS", mode: .deny, blockedBundleIDs: blockedApps),
        .blocked, "deny: listed app is blocked")
    equal(
        appVerdict(bundleID: "com.apple.dt.Xcode", mode: .deny, blockedBundleIDs: blockedApps),
        .allowed, "deny: unlisted app is allowed")

    // Asymmetry with site rules, on purpose: an app allow-list would lock the
    // user out of Finder and system dialogs.
    equal(
        appVerdict(bundleID: "com.apple.finder", mode: .allow, blockedBundleIDs: blockedApps),
        .allowed, "allow mode does NOT invert app rules")
    equal(
        appVerdict(bundleID: "com.apple.MobileSMS", mode: .allow, blockedBundleIDs: blockedApps),
        .blocked, "allow mode still blocks listed apps")

    equal(
        appVerdict(
            bundleID: "com.bhagat.timepasspanel", mode: .deny,
            blockedBundleIDs: ["com.bhagat.timepasspanel"]),
        .allowed, "the app never blocks itself")
}
