#!/usr/bin/env bash
# Downloads the engines that get bundled into the app (Apple Silicon) and verifies
# each one against its published SHA-256. Run before build_app.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/Vendor/bin"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BIN"

get() { curl --fail --location --silent --show-error -o "$2" "$1"; }

verify() {  # <file> <checksum file> <name in checksum file>
  local expected actual
  expected="$(awk -v n="$3" 'NF==1 || $2==n || $2=="*"n {print $1; exit}' "$2")"
  actual="$(shasum -a 256 "$1" | awk '{print $1}')"
  [[ -n "$expected" && "$expected" == "$actual" ]] || { echo "!! checksum mismatch: $3" >&2; exit 1; }
}

echo "==> yt-dlp"
BASE="https://github.com/yt-dlp/yt-dlp/releases/latest/download"
get "$BASE/yt-dlp_macos" "$TMP/yt-dlp_macos"
get "$BASE/SHA2-256SUMS" "$TMP/sums"
verify "$TMP/yt-dlp_macos" "$TMP/sums" yt-dlp_macos
install -m 755 "$TMP/yt-dlp_macos" "$BIN/yt-dlp_macos"

for tool in ffmpeg ffprobe; do
  echo "==> $tool"
  URL="$(curl --fail --silent -o /dev/null -w '%{redirect_url}' \
    "https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/$tool.zip")"
  get "$URL" "$TMP/$tool.zip"
  get "$URL.sha256" "$TMP/sums"
  verify "$TMP/$tool.zip" "$TMP/sums" "$tool.zip"
  ditto -x -k "$TMP/$tool.zip" "$TMP/$tool"
  install -m 755 "$TMP/$tool/$tool" "$BIN/$tool"
done

echo "==> deno"
BASE="https://github.com/denoland/deno/releases/latest/download"
FILE="deno-aarch64-apple-darwin.zip"
get "$BASE/$FILE" "$TMP/$FILE"
get "$BASE/$FILE.sha256sum" "$TMP/sums"
verify "$TMP/$FILE" "$TMP/sums" "$FILE"
ditto -x -k "$TMP/$FILE" "$TMP/deno"
install -m 755 "$TMP/deno/deno" "$BIN/deno"

echo "Done. Engines in $BIN"
