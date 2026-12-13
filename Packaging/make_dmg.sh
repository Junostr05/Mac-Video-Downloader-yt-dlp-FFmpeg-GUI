#!/usr/bin/env bash
# Packs "build/Video Downloader.app" into a drag-to-Applications disk image.
# Run build_app.sh first. Finder arranges the window, so macOS may ask once
# whether the terminal may control Finder.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Video Downloader.app"
VOLUME="Video Downloader"
[[ -d "$APP" ]] || { echo "!! Build the app first: ./Packaging/build_app.sh" >&2; exit 1; }
[[ ! -e "/Volumes/$VOLUME" ]] || { echo "!! Eject the open \"$VOLUME\" image first." >&2; exit 1; }

VERSION="$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)"
OUT="$ROOT/build/Video-Downloader-$VERSION.dmg"
TMP="$(mktemp -d)"
MOUNTED=""
cleanup() { [[ -z "$MOUNTED" ]] || hdiutil detach "$MOUNTED" -force >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT

echo "==> Contents"
mkdir -p "$TMP/root/.background"
ditto "$APP" "$TMP/root/Video Downloader.app"
ln -s /Applications "$TMP/root/Programme"
swift "$ROOT/Packaging/dmg_background.swift" "$TMP/bg.png" 1
swift "$ROOT/Packaging/dmg_background.swift" "$TMP/bg@2x.png" 2
tiffutil -cathidpicheck "$TMP/bg.png" "$TMP/bg@2x.png" -out "$TMP/root/.background/background.tiff" >/dev/null 2>&1

echo "==> Writable image"
hdiutil create -quiet -srcfolder "$TMP/root" -volname "$VOLUME" -fs HFS+ -format UDRW -size 60m "$TMP/rw.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$TMP/rw.dmg"
MOUNTED="/Volumes/$VOLUME"

echo "==> Window layout"
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 160, 860, 608}
    set options to icon view options of container window
    set arrangement of options to not arranged
    set icon size of options to 128
    set text size of options to 13
    set background picture of options to file ".background:background.tiff"
    set position of item "Video Downloader.app" of container window to {180, 170}
    set position of item "Programme" of container window to {480, 170}
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT

# Finder writes .DS_Store a moment after closing the window.
for _ in $(seq 1 20); do [[ -s "$MOUNTED/.DS_Store" ]] && break; perl -e 'select(undef,undef,undef,0.5)'; done
[[ -s "$MOUNTED/.DS_Store" ]] || { echo "!! Finder did not save the layout." >&2; exit 1; }
# Volume icon last: arranging the window in Finder drops it again.
cp "$APP/Contents/Resources/AppIcon.icns" "$MOUNTED/.VolumeIcon.icns"
xcrun SetFile -a C "$MOUNTED"
rm -rf "$MOUNTED/.fseventsd"
sync
hdiutil detach -quiet "$MOUNTED"
MOUNTED=""

echo "==> Compressing"
rm -f "$OUT"
hdiutil convert -quiet "$TMP/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT"
hdiutil verify -quiet "$OUT"
echo "Done: $OUT"
