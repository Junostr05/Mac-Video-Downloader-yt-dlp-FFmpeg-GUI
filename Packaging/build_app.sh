#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Video Downloader.app"
EXEC="VideoDownloader"

echo "==> Compiling"
MIN_OS="15.5"
FLAGS=(-c release --arch arm64
  -Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_OS" -Xlinker "$(xcrun --show-sdk-version)")
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/$EXEC"

echo "==> Assembling"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp "$BIN" "$APP/Contents/MacOS/$EXEC"
cp Packaging/Info.plist "$APP/Contents/Info.plist"

strip -S "$APP/Contents/MacOS/$EXEC"

echo "==> Icon"
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
xcrun actool "$ROOT/Packaging/AppIcon.icon" --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --output-partial-info-plist "$ICON_TMP/partial.plist" --platform macosx \
  --minimum-deployment-target "$MIN_OS" --target-device mac --errors >/dev/null

echo "==> Languages"
python3 -I Packaging/Localization/make_strings.py write "$APP/Contents/Resources"

echo "==> Engines"
ENGINES=()
if [[ "${1:-}" == "--with-engines" ]]; then
  ENGINES=(yt-dlp_macos ffmpeg ffprobe deno)
else
  echo "   not bundled (the app installs its own copy)"
fi
for tool in ${ENGINES[@]+"${ENGINES[@]}"}; do
  source="Vendor/bin/$tool"
  target="$APP/Contents/Resources/bin/$tool"
  [[ -f "$source" ]] || { echo "   $tool: not bundled (the app can install it)"; continue; }
  if [[ "$tool" != yt-dlp_macos ]] && lipo -archs "$source" | grep -q x86_64; then
    lipo "$source" -thin arm64 -output "$target"
  else
    cp "$source" "$target"
  fi
  chmod +x "$target"
  echo "   $tool: bundled"
done

PATCH=$(( $(cat Packaging/build_number.txt 2>/dev/null || echo 0) + 1 ))
echo "$PATCH" > Packaging/build_number.txt
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 2.0.$PATCH" \
  -c "Set :CFBundleVersion 2.0.$PATCH" "$APP/Contents/Info.plist"

echo "==> Signing (ad hoc)"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "Done: $APP (2.0.$PATCH)"
