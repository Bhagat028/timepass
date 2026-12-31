#!/bin/sh
# Formats the Swift code with the formatter that ships with Swift 6, using the
# settings in .swift-format. With --check it changes nothing and fails if a file
# is not formatted.
set -eu

cd "$(dirname "$0")/.."
if [ "${1:-}" = "--check" ]; then
  swift format lint --strict --recursive Sources mac/Sources tests
  echo "formatted"
else
  swift format format --in-place --recursive Sources mac/Sources tests
fi
