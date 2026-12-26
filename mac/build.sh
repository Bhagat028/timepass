#!/bin/sh
# Builds TimepassPanel.app. Needs only the Xcode Command Line Tools.
set -eu

cd "$(dirname "$0")/.."
APP="build/TimepassPanel.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swift build -c release --product TimepassPanel
swift build -c release --product TimepassMCP

cp .build/release/TimepassPanel "$APP/Contents/MacOS/TimepassPanel"
cp .build/release/TimepassMCP "$APP/Contents/MacOS/TimepassMCP"
cp mac/Info.plist "$APP/Contents/Info.plist"
cp index.html time-map.html block.html welcome.html add-task.js garden.js story.js habits.js planner.js icons.js dashboard.js dashboard.css garden-trees.webp garden-animals.webp garden-trees-CREDITS.md "$APP/Contents/Resources/"

# Ad-hoc signature so macOS will run it locally. The designated requirement
# names the bundle identifier instead of the default per-build hash: macOS keys
# privacy grants (such as reading Structured's data from another app's
# container) to that requirement, and a hash would silently revoke the grant
# on every rebuild.
codesign --force --sign - "$APP/Contents/MacOS/TimepassMCP"
codesign --force --sign - \
  --requirements '=designated => identifier "com.bhagat.timepasspanel"' "$APP"

echo "built $PWD/$APP"
