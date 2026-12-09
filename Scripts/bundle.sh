#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$root/.build/clang-cache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

swift build -c release --product Constella "$@"
binary_dir=$(swift build -c release --show-bin-path "$@")
scratch=$(mktemp -d "${TMPDIR:-/tmp}/constella-bundle.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
iconset="$scratch/Constella.iconset"
mkdir -p "$iconset"
swift Scripts/render-icon.swift constella.svg "$scratch/icon.png"

for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$scratch/icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" "$scratch/icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done

bundle="$root/dist/Constella.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/Constella" "$bundle/Contents/MacOS/Constella"
install -m 644 Scripts/Info.plist "$bundle/Contents/Info.plist"
iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/Constella.icns"
codesign --force --sign "${CONSTELLA_SIGN_IDENTITY:--}" "$bundle"
printf '%s\n' "$bundle"
