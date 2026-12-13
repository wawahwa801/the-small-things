#!/bin/zsh
# Run after the release build, with a desktop session.
set -euo pipefail
cd "$(dirname "$0")/.."
products=build/derived/Build/Products/Release
swiftc -target "$(uname -m)-apple-macosx14.0" -D MENU_TESTS -I "$products" "$products/SmallThingsCore.o" \
  App/*.swift tests/QuickMenuTests.swift -o build/check-menus
build/check-menus
