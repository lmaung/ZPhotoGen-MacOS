#!/usr/bin/env bash
#
# Turns a square source image into Resources/ZPhotoGen.icns.
#
# Usage: Scripts/make-icon.sh path/to/icon.{svg,png}
#
# Give it the largest square artwork you have — 1024x1024 or better. macOS picks
# a size per context, from 16pt in a list to 512pt in Finder, so every rung of
# the ladder gets generated. Artwork below 1024 is upscaled and will look soft
# in Finder; sips will warn rather than fail.
#
# Note that macOS does not round the corners for you. A full-bleed square image
# will render as a square tile next to every other rounded app icon. Supply
# artwork that already has the rounded-superellipse shape and transparency
# outside it.
#
# SVG sources are accepted: Image I/O on macOS 26 reads them. They are
# rasterised once at 1024 and the smaller sizes are downsampled from that, which
# antialiases better than rendering vectors at 16 pixels. Be aware that sips
# ignores SVG filter effects such as feDropShadow and feGaussianBlur, so shadows
# and glows in the source will be missing.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:-}"

if [[ -z "$SRC" || ! -f "$SRC" ]]; then
  echo "usage: $0 <square-image.png>" >&2
  exit 2
fi

# Rasterise vector sources up front so every size downsamples from one render.
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

if [[ "${SRC##*.}" == "svg" || "${SRC##*.}" == "SVG" ]]; then
  echo "rasterising SVG at 1024x1024"
  sips -s format png -z 1024 1024 "$SRC" --out "$WORKDIR/source.png" >/dev/null
  SRC="$WORKDIR/source.png"
fi

WIDTH=$(sips -g pixelWidth "$SRC" | awk '/pixelWidth/{print $2}')
HEIGHT=$(sips -g pixelHeight "$SRC" | awk '/pixelHeight/{print $2}')

if [[ "$WIDTH" != "$HEIGHT" ]]; then
  echo "warning: source is ${WIDTH}x${HEIGHT}, not square; it will be distorted" >&2
fi
if (( WIDTH < 1024 )); then
  echo "warning: source is ${WIDTH}px wide; 1024 or larger is recommended" >&2
fi

ICONSET="$WORKDIR/ZPhotoGen.iconset"
mkdir -p "$ICONSET"

# name:pixels — the @2x entries are the same pixel size as the next rung up.
for spec in \
  icon_16x16:16 icon_16x16@2x:32 \
  icon_32x32:32 icon_32x32@2x:64 \
  icon_128x128:128 icon_128x128@2x:256 \
  icon_256x256:256 icon_256x256@2x:512 \
  icon_512x512:512 icon_512x512@2x:1024
do
  name="${spec%%:*}"; px="${spec##*:}"
  sips -z "$px" "$px" "$SRC" --out "$ICONSET/${name}.png" >/dev/null
done

iconutil --convert icns "$ICONSET" --output "$ROOT/Resources/ZPhotoGen.icns"

echo "wrote Resources/ZPhotoGen.icns"
ls -lh "$ROOT/Resources/ZPhotoGen.icns" | awk '{print "  size:", $5}'
echo "now run: Scripts/make-app.sh"
