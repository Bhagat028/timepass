# Working on Timepass

[Back to the README](../README.md)

## Run the tests

```bash
./mac/test.sh
```

This runs every test there is. It uses a spare home folder, so it can run beside an
installed Timepass without touching its data.

| What | How to run it alone |
| --- | --- |
| The logic in `Sources/FocusCore` | `swift run FocusCoreTests` |
| The Garden at every panel size, over a week | `swift tests/garden-week/main.swift` |
| The numbers behind Week and planning | `node tests/habits/check.js`, `node tests/planner/check.js` |
| The charts on Day and Week | `node tests/dashboard/check.js` |
| Plans read from Calendar, Reminders and Todoist | part of `./mac/test.sh` |
| The whole chain, from a made-up day to what the pages show | part of `./mac/test.sh` |

The logic tests also check that [the MCP page](mcp.md) and `docs/mcp-tools.json` match the
server. After adding or changing a tool, edit the page by hand and write the list again
with `UPDATE_DOCS=1 swift run FocusCoreTests`.

The Swift tests are a plain program with a small harness
(`Sources/FocusCoreTests/Harness.swift`), so they need only the command line tools. The
three `node` checks are skipped when Node is not installed.

The whole-chain test builds its made-up day around the time it is now. It needs a few
hours behind it and one ahead, so run it between 5am and 10:10pm.

## Format the code

```bash
./mac/format.sh
```

This formats every Swift file with the formatter that ships with Swift 6, using the
settings in `.swift-format`: four spaces, lines up to 140 characters. `./mac/format.sh --check`
changes nothing and fails if a file is not formatted. It is not part of `./mac/test.sh`,
because another version of Swift can format a line differently, and that must not fail
the tests of someone who changed nothing.

The commit that formatted everything at once is listed in `.git-blame-ignore-revs`, so
`git blame` and GitHub skip it.

## Review the Garden across a week

Run `swift tests/garden-week/main.swift` from the project root, then open
`build/garden-week/index.html`. The size picker shows the same seven sample
days at six sizes. The checks also cover widths and heights between these examples.
The preview runs the panel in WebKit with a local test clock and synthetic tasks.

To preview a draft before changing the app, pass a directory containing the draft
`index.html` and its scripts and images as the last argument. The full test suite
regenerates the preview from the project version.

## Run in a browser

Open `index.html`. No build step, no dependencies.

## Make a release

```bash
./mac/release.sh
```

This builds the app for Apple silicon and Intel Macs in one, zips it as
`build/TimepassPanel.zip` and prints its checksum. Tag the commit, then attach the zip to a
GitHub release under that same name, so the download address in the README keeps working.

Design drafts for a later version are in [docs/design](design/README.md).

## Layout

```
index.html                        the panel: plain JavaScript, no build step
time-map.html                     the time map: Day, Week, Garden and Topics
dashboard.js  dashboard.css       the charts on Day and Week
block.html                        the page shown in place of a blocked site
welcome.html                      the first run: what it is, permissions, a first task
garden.js  story.js  icons.js     shared by the panel and the time map
habits.js  planner.js             the numbers behind the Week page and planning
add-task.js                       the form that adds a task
Sources/FocusCore/                the logic, in Swift, with no AppKit
Sources/FocusCoreTests/           its tests
Sources/TimepassMCP/              the MCP server
mac/Sources/                      AppKit + WKWebView host (main.swift, AppDelegate.swift)
mac/Info.plist                    LSUIElement bundle: menu bar only, no Dock icon
mac/build.sh                      builds the menu bar app
mac/release.sh                    builds it for Apple silicon and Intel, and zips it for a release
mac/test.sh                       runs every test, beside the app and without its data
mac/format.sh                     formats the Swift code; with --check it only reports
tests/                            the tests of the pages, of plans from other planners, and of the whole chain
```

The Mac app doesn't reimplement the panel. It bundles the same `index.html` and
loads it in a `WKWebView`, injecting `html.embed` (drops the page chrome) and
`window.TIMEPASS_PROPS` (the settings) before the page script runs. The page reports
its natural size back over a `panelSize` message so the panel fits it exactly.
