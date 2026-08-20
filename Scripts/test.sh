#!/usr/bin/env bash
#
# Runs the test suite.
#
# The flags exist because only Command Line Tools is installed. Swift Testing
# ships inside CLT but is not on the default search or runtime paths, and the
# Xcode-style build backend fails to load its macro plugin, so we pin the native
# backend and point at the framework plus its interop dylib explicitly.
# Installing full Xcode makes all of this unnecessary — plain `swift test` works.

set -euo pipefail

DEV="$(xcode-select -p)"
FRAMEWORKS="$DEV/Library/Developer/Frameworks"
LIBS="$DEV/Library/Developer/usr/lib"

exec swift test --build-system native \
  -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$LIBS" \
  "$@"
