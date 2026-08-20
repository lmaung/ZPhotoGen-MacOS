#!/usr/bin/env bash
#
# Builds the vendored stable-diffusion.cpp with the Metal backend.
#
# GGML_METAL_EMBED_LIBRARY is required when only Command Line Tools are
# installed: xcrun has no `metal` compiler, so shaders are embedded as source
# and compiled at runtime instead. Installing full Xcode would allow a
# precompiled .metallib, which is what a shipping build should use.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/vendor/stable-diffusion.cpp"
BUILD="$SRC/build"

if [[ ! -f "$SRC/CMakeLists.txt" ]]; then
  echo "error: vendored stable-diffusion.cpp is missing." >&2
  echo "run: git submodule update --init --recursive" >&2
  exit 1
fi

cmake -B "$BUILD" -S "$SRC" \
  -DCMAKE_BUILD_TYPE=Release \
  -DSD_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DSD_BUILD_EXAMPLES=OFF

cmake --build "$BUILD" --config Release -j "$(sysctl -n hw.ncpu)"

echo
echo "built:"
find "$BUILD" -name 'libstable-diffusion.a' -o -name 'libggml*.a' | sed 's/^/  /'
