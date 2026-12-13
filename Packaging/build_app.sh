#!/usr/bin/env bash
# Builds "build/Video Downloader.app" for Apple Silicon (macOS 27+).
# The app downloads and updates its own single copy of the engines, so nothing is
# stored twice. --with-engines also puts Vendor/bin inside the app (offline first
# start, about 130 MB larger).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Video Downloader.app"
EXEC="VideoDownloader"

echo "==> Compiling"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/$EXEC"

echo "==> Assembling"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp "$BIN" "$APP/Contents/MacOS/$EXEC"
cp Packaging/Info.plist "$APP/Contents/Info.plist"

# The linker's debug map lists source and object paths, including the user name of
# whoever built it. Remove it before signing.
strip -S "$APP/Contents/MacOS/$EXEC"

echo "==> Icon"
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
xcrun actool "$ROOT/Packaging/AppIcon.icon" --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --output-partial-info-plist "$ICON_TMP/partial.plist" --platform macosx \
  --minimum-deployment-target 27.0 --target-device mac --errors >/dev/null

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
  # FFmpeg builds may be universal; drop the Intel half. yt-dlp is a PyInstaller
  # archive that must not be rewritten.
  if [[ "$tool" != yt-dlp_macos ]] && lipo -archs "$source" | grep -q x86_64; then
    lipo "$source" -thin arm64 -output "$target"
  else
    cp "$source" "$target"
  fi
  chmod +x "$target"
  echo "   $tool: bundled"
done

# 2.0.<n>: the last number counts builds.
PATCH=$(( $(cat Packaging/build_number.txt 2>/dev/null || echo 0) + 1 ))
echo "$PATCH" > Packaging/build_number.txt
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 2.0.$PATCH" \
  -c "Set :CFBundleVersion 2.0.$PATCH" "$APP/Contents/Info.plist"

echo "==> Signing (ad hoc)"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "Done: $APP (2.0.$PATCH)"
