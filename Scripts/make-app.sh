#!/usr/bin/env bash
#
# Assembles ZPhotoGen.app from the SwiftPM executable.
#
# Done by hand because xcodebuild requires full Xcode. The bundle matters beyond
# tidiness: a bare executable gets no Dock icon, no menu bar ownership, and no
# reliable window activation.
#
# The result is unsigned. It runs locally, but Gatekeeper will quarantine it on
# any other machine — shipping needs Developer ID signing and notarization,
# which also require Xcode.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
BIN="$ROOT/.build/$CONFIG/ZPhotoGen"
APP="$ROOT/dist/ZPhotoGen.app"

if [[ ! -x "$BIN" ]]; then
  echo "error: $BIN not found. Run: swift build -c $CONFIG --build-system native" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/ZPhotoGen"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The icon is optional: the bundle is valid without it and macOS falls back to
# the generic application icon. Build Resources/ZPhotoGen.icns first with
# Scripts/make-icon.sh.
if [[ -f "$ROOT/Resources/ZPhotoGen.icns" ]]; then
  cp "$ROOT/Resources/ZPhotoGen.icns" "$APP/Contents/Resources/ZPhotoGen.icns"
else
  echo "note: no Resources/ZPhotoGen.icns yet - using the generic app icon"
fi

# Ad-hoc signature. Not distribution signing, but without it macOS treats the
# bundle with more suspicion than necessary on the build machine.
codesign --force --sign - --timestamp=none "$APP" 2>/dev/null || \
  echo "note: ad-hoc signing unavailable; the app will still run locally"

echo "built $APP"
du -sh "$APP" | awk '{print "  size:", $1}'
