#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
bundle="${1:-$root/dist/Constella.app}"
architecture="${2:-$(uname -m)}"
plist="$bundle/Contents/Info.plist"

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

codesign --verify --strict "$bundle"
plutil -lint "$plist"

[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == org.constella.nfs ]] || fail 'Unexpected bundle identifier.'
[[ "$(plutil -extract CFBundlePackageType raw "$plist")" == APPL ]] || fail 'Expected an application bundle.'
[[ "$(plutil -extract LSUIElement raw "$plist")" == true ]] || fail 'Expected a menu bar application.'
network_description=$(plutil -extract NSLocalNetworkUsageDescription raw "$plist") || fail 'Missing local network usage description.'
[[ -n "$network_description" ]] || fail 'Empty local network usage description.'

resources="$bundle/Contents/Resources/Constella_ConstellaApp.bundle/Contents/Resources/Resources"
[[ -s "$resources/mark-github-16.svg" && -s "$resources/Octicons-LICENSE.txt" ]] ||
    fail 'Missing GitHub mark or its license.'

for key in CFBundleShortVersionString CFBundleVersion; do
    expected=$(plutil -extract "$key" raw "$root/Scripts/Info.plist")
    [[ -n "$expected" && "$(plutil -extract "$key" raw "$plist")" == "$expected" ]] || fail "Unexpected $key."
done

executable_name=$(plutil -extract CFBundleExecutable raw "$plist")
[[ "$executable_name" == Constella ]] || fail 'Unexpected bundle executable.'
executable="$bundle/Contents/MacOS/$executable_name"
[[ -x "$executable" ]] || fail 'Missing or non-executable Mach-O file.'
xcrun lipo "$executable" -verify_arch "$architecture" || fail "Missing Mach-O slice for $architecture."

minimum=$(plutil -extract LSMinimumSystemVersion raw "$plist")
if ! xcrun vtool -show-build "$executable" | awk -v expected="$minimum" '
    function version(value, parts) {
        split(value, parts, ".")
        return sprintf("%d.%d.%d", parts[1], parts[2], parts[3])
    }
    $1 == "platform" { if ($2 != "MACOS") exit 1 }
    $1 == "minos" { found = 1; if (version($2) != version(expected)) exit 1 }
    END { if (!found) exit 1 }
'; then
    fail "Mach-O deployment target does not match LSMinimumSystemVersion ($minimum)."
fi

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

printf 'Verified signature, launch metadata, macOS %s deployment target, %s architecture and all 10 icon variants.\n' "$minimum" "$architecture"
