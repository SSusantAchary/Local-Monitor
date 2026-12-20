#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:-$project/build/LocalMonitor.app}"
image="${2:-$project/build/LocalMonitor-0.1.0-development-arm64.dmg}"

[[ -d "$app" && "${app##*/}" == LocalMonitor.app ]] || { echo "Missing app bundle: $app" >&2; exit 1; }
[[ "$image" == *.dmg ]] || { echo "Destination must end in .dmg: $image" >&2; exit 1; }

if [[ -e "$image" ]]; then
    rm -f "$image"
fi

background="$project/packaging/dmg-background.png"
volume="LocalMonitor"
staging="$(mktemp -d "${TMPDIR:-/tmp}/localmonitor-dmg.XXXXXX")"
rw="$(mktemp "${TMPDIR:-/tmp}/localmonitor-rw.XXXXXX").dmg"
trap 'hdiutil detach "/Volumes/$volume" -force >/dev/null 2>&1 || true; rm -rf "$staging" "$rw"' EXIT

ditto "$app" "$staging/LocalMonitor.app"
ln -s /Applications "$staging/Applications"
codesign --verify --deep --strict "$staging/LocalMonitor.app"

hdiutil detach "/Volumes/$volume" -force >/dev/null 2>&1 || true
hdiutil create -format UDRW -volname "$volume" -srcfolder "$staging" "$rw" >/dev/null
hdiutil attach "$rw" >/dev/null
sleep 1

if [[ -f "$background" ]]; then
    mkdir -p "/Volumes/$volume/.background"
    cp "$background" "/Volumes/$volume/.background/background.png"
fi

osascript <<APPLESCRIPT >/dev/null 2>&1 || true
tell application "Finder"
  tell disk "$volume"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {100, 100, 740, 460}
    set theViewOptions to the icon view options of container window
    set arrangement of theViewOptions to not arranged
    set icon size of theViewOptions to 96
    set position of item "LocalMonitor.app" of container window to {160, 180}
    set position of item "Applications" of container window to {480, 180}
    try
      set background picture of theViewOptions to file ".background:background.png"
    end try
    close
    open
    update without registering applications
    delay 1
  end tell
end tell
APPLESCRIPT

sync
hdiutil detach "/Volumes/$volume" -force >/dev/null
hdiutil convert "$rw" -format ULMO -o "$image" >/dev/null
hdiutil verify "$image"
shasum -a 256 "$image"
