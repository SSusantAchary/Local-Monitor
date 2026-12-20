#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
binary="${1:-$project/.build/release/LocalMonitor}"
app="${2:-$project/build/LocalMonitor.app}"

[[ -x "$binary" ]] || { echo "Missing executable: $binary (run 'make build' first)" >&2; exit 1; }
[[ "$app" == *.app ]] || { echo "Destination must end in .app: $app" >&2; exit 1; }

if [[ -e "$app" ]]; then
    rm -rf "$app"
fi

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$binary" "$app/Contents/MacOS/LocalMonitor"
install -m 644 "$project/packaging/Info.plist" "$app/Contents/Info.plist"
install -m 644 "$project/packaging/LocalMonitor.icns" "$app/Contents/Resources/LocalMonitor.icns"
install -m 644 "$project/README.md" "$app/Contents/Resources/README.md"

identity="${LOCALMONITOR_SIGN_IDENTITY:--}"
sign_options=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    sign_options+=(--options runtime --timestamp)
fi

codesign "${sign_options[@]}" "$app"
codesign --verify --deep --strict "$app"
echo "Packaged $app"
