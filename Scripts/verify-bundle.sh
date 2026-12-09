#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
bundle="${1:-$root/dist/Constella.app}"
codesign --verify --strict "$bundle"

icon_name=$(plutil -extract CFBundleIconFile raw "$bundle/Contents/Info.plist")
scratch=$(mktemp -d "${TMPDIR:-/tmp}/constella-verify.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
iconset="$scratch/Constella.iconset"
iconutil -c iconset "$bundle/Contents/Resources/$icon_name" -o "$iconset"

for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [ "$scale" -eq 2 ]; then suffix="@2x"; fi
        name="icon_${size}x${size}${suffix}.png"
        pixels=$((size * scale))
        if ! sips -g pixelWidth -g pixelHeight -g hasAlpha "$iconset/$name" | awk -v pixels="$pixels" '
            $1 == "pixelWidth:"  { width = $2 }
            $1 == "pixelHeight:" { height = $2 }
            $1 == "hasAlpha:"    { alpha = $2 }
            END { exit !(width == pixels && height == pixels && alpha == "yes") }
        '; then
            printf 'Expected a %sx%s image with alpha: %s\n' "$pixels" "$pixels" "$name" >&2
            exit 1
        fi
    done
done

printf 'Verified bundle signature and all 10 icon variants.\n'
