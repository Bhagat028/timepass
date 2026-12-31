#!/bin/sh
# Makes the download for a release: the app for Apple silicon and Intel Macs in one,
# zipped as build/TimepassPanel.zip, with its checksum.
set -eu

cd "$(dirname "$0")/.."
ZIP="build/TimepassPanel.zip"

./mac/build.sh --universal
rm -f "$ZIP"
# Without the Mac's extra attributes: unzip would write them out as files inside the
# app, and files the signature does not know break it.
ditto -c -k --keepParent --norsrc --noextattr --noqtn build/TimepassPanel.app "$ZIP"

# What someone downloads must still be whole, so it is unzipped and checked here.
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
unzip -q "$ZIP" -d "$OUT"
codesign --verify --deep --strict "$OUT/TimepassPanel.app"

echo "made $PWD/$ZIP"
echo "runs on: $(lipo -archs "$OUT/TimepassPanel.app/Contents/MacOS/TimepassPanel")"
shasum -a 256 "$ZIP"
