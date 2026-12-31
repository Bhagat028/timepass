import Foundation
import FocusCore

func runBrowserTargetTests() {
    print("\n-- browser targets --")

    // The dialect guard. Safari and Chromium differ by exactly one word, so a
    // copy-paste that misses it produces a script that runs, returns nothing, and
    // blocks nothing. These assertions are here to make that fail loudly.
    check(
        BrowserTarget.safari.readScript.contains("current tab"),
        "Safari reads `current tab`")
    check(
        !BrowserTarget.safari.readScript.contains("active tab"),
        "Safari does NOT say `active tab`")
    for target in [BrowserTarget.brave, .chrome] {
        check(
            target.readScript.contains("active tab"),
            "\(target.appName) reads `active tab`")
        check(
            !target.readScript.contains("current tab"),
            "\(target.appName) does NOT say `current tab`")
    }

    for target in BrowserTarget.all {
        check(
            target.readScript.contains("exists front window"),
            "\(target.appName)'s read script checks for a window, so asking never launches it")
        check(
            target.writeScriptTemplate.contains("exists front window"),
            "\(target.appName)'s write script checks too")
        check(
            target.readScript.contains("tell application \"\(target.appName)\""),
            "\(target.appName)'s script addresses it by name")
        equal(
            target.writeScriptTemplate.components(separatedBy: "%@").count, 2,
            "\(target.appName)'s write template has exactly one placeholder")
    }

    // Tracking must not name a site from a private window. Blocking must still see
    // it, or incognito would be the way around every rule.
    for target in [BrowserTarget.brave, .chrome] {
        for script in [target.trackScript, target.titleScript] {
            check(
                script.contains("if mode of front window is \"incognito\" then return \"\""),
                "\(target.appName) tracking says nothing about an incognito window")
        }
        check(
            target.trackScript.contains("return URL of active tab"),
            "\(target.appName) tracking reads the active tab otherwise")
        check(
            !target.readScript.contains("incognito"),
            "\(target.appName) blocking still works in incognito")
    }
    check(
        BrowserTarget.safari.trackScript.contains("return URL of current tab"),
        "Safari tracking reads `current tab`")
    check(
        !BrowserTarget.safari.trackScript.contains("mode of"),
        "Safari is not asked for a window mode it does not have")
    check(
        BrowserTarget.all.allSatisfy { $0.trackScript.contains("exists front window") },
        "every tracking script checks for a window")
    check(ActivityDay.siteKey("") == nil, "and an empty answer is no site at all")

    // AppleScript addresses the app name, which is not the bundle id. Conflating
    // them produces a script that cannot find its target.
    check(
        BrowserTarget.brave.appName != BrowserTarget.brave.bundleID,
        "Brave's AppleScript name differs from its bundle id")
    check(
        BrowserTarget.chrome.appName != BrowserTarget.chrome.bundleID,
        "Chrome's AppleScript name differs from its bundle id")
    equal(BrowserTarget.brave.appName, "Brave Browser", "Brave is addressed as \"Brave Browser\"")
    equal(BrowserTarget.chrome.appName, "Google Chrome", "Chrome is addressed as \"Google Chrome\"")

    equal(
        Set(BrowserTarget.all.map(\.bundleID)).count, BrowserTarget.all.count,
        "every target has a distinct bundle id")
    equal(
        Set(BrowserTarget.all.map(\.appName)).count, BrowserTarget.all.count,
        "every target has a distinct app name")
    check(
        !BrowserTarget.all.contains { $0.appName.lowercased().contains("firefox") },
        "Firefox is absent — its AppleScript cannot read the active tab at all")

    equal(
        BrowserTarget.escapeForAppleScript("https://x.com/\"a"),
        "https://x.com/\\\"a", "a quote in a URL is escaped")
    equal(
        BrowserTarget.escapeForAppleScript("a\\b"), "a\\\\b",
        "a backslash is escaped first, so the quote escaping cannot be doubled")

    let written = BrowserTarget.safari.writeScript(for: "file:///tmp/block.html?name=A%20B")
    check(
        written.contains("file:///tmp/block.html?name=A%20B"),
        "the destination URL lands in the write script")
    check(!written.contains("%@"), "and the placeholder is gone")
}
