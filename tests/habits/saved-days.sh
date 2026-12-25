#!/bin/sh
# Tells the habits in this Mac's own saved days. Reads them and changes nothing.
set -eu
cd "$(dirname "$0")/../.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -parse-as-library -emit-library -static -emit-module -module-name FocusCore \
  -emit-module-path "$OUT/FocusCore.swiftmodule" -o "$OUT/libFocusCore.a" Sources/FocusCore/*.swift
cp tests/habits/saved-days.swift "$OUT/main.swift"
swiftc -I "$OUT" -L "$OUT" -lFocusCore -o "$OUT/tell" "$OUT/main.swift"
"$OUT/tell" "$PWD" "$@"
