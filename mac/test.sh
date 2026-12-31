#!/bin/sh
# Every test there is: the logic, then plans read from other planners, then the whole
# chain from a made-up day to what the pages show. Runs beside the installed app and
# never touches its data.
set -eu

cd "$(dirname "$0")/.."
# A warning fails here, so the build stays free of them. build.sh does not do this:
# a newer Swift may warn about something new, and that must not stop an install.
swift build -Xswiftc -warnings-as-errors
swift run -Xswiftc -warnings-as-errors FocusCoreTests
swift tests/garden-week/main.swift
if command -v node >/dev/null; then node tests/habits/check.js; node tests/planner/check.js; node tests/dashboard/check.js; fi

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
mkdir "$OUT/home"
swiftc -parse-as-library -emit-library -static -emit-module -module-name FocusCore \
  -emit-module-path "$OUT/FocusCore.swiftmodule" -o "$OUT/libFocusCore.a" Sources/FocusCore/*.swift
# Plans from other planners, with a made-up calendar and a made-up Todoist.
swiftc -module-name PlanTests -I "$OUT" -L "$OUT" -lFocusCore -o "$OUT/plans" \
  $(ls mac/Sources/*.swift | grep -v '/main.swift$') Sources/FocusCoreTests/Harness.swift tests/plans/main.swift
CFFIXED_USER_HOME="$OUT/home" "$OUT/plans" "$PWD" "$OUT/home"

# The real app without its last line, the one that starts it.
swiftc -module-name ChainTests -I "$OUT" -L "$OUT" -lFocusCore -o "$OUT/chain" \
  $(ls mac/Sources/*.swift | grep -v '/main.swift$') Sources/FocusCoreTests/Harness.swift tests/chain/main.swift
CFFIXED_USER_HOME="$OUT/home" "$OUT/chain" "$PWD" "$OUT/home"
