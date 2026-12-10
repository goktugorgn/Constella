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
swift Scripts/render-icon.swift constella.svg "$scratch/Constella.icns"

bundle="$root/dist/Constella.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$binary_dir/Constella" "$bundle/Contents/MacOS/Constella"
install -m 644 Scripts/Info.plist "$bundle/Contents/Info.plist"
install -m 644 "$scratch/Constella.icns" "$bundle/Contents/Resources/Constella.icns"
mkdir -p "$bundle/Contents/Resources/GitHub"
install -m 644 Sources/ConstellaApp/Resources/mark-github-16.svg \
    Sources/ConstellaApp/Resources/Octicons-LICENSE.txt "$bundle/Contents/Resources/GitHub"
codesign --force --sign "${CONSTELLA_SIGN_IDENTITY:--}" "$bundle"
printf '%s\n' "$bundle"
