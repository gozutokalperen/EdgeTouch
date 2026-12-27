#!/usr/bin/env bash
set -euo pipefail

APPCAST_URL="${EDGETOUCH_APPCAST_URL:-https://github.com/gozutokalperen/EdgeTouch/releases/latest/download/appcast.json}"
DEST_APP="/Applications/EdgeTouch.app"
TMP_DIR="$(mktemp -d -t edgetouch-install.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Fetching latest EdgeTouch release manifest..."
MANIFEST_PATH="$TMP_DIR/appcast.json"
curl -fsSL "$APPCAST_URL" -o "$MANIFEST_PATH"

read -r VERSION DOWNLOAD_URL EXPECTED_SHA < <(python3 - "$MANIFEST_PATH" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    m = json.load(f)
print(m["version"], m["downloadURL"], m["sha256"])
PY
)

echo "==> Downloading EdgeTouch v${VERSION}..."
ZIP_PATH="$TMP_DIR/EdgeTouch.zip"
curl -fsSL "$DOWNLOAD_URL" -o "$ZIP_PATH"

echo "==> Verifying SHA-256 checksum..."
ACTUAL_SHA="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
    echo "Error: SHA-256 mismatch! Expected $EXPECTED_SHA, got $ACTUAL_SHA" >&2
    exit 1
fi

echo "==> Extracting EdgeTouch.app..."
EXTRACT_DIR="$TMP_DIR/extracted"
mkdir -p "$EXTRACT_DIR"
/usr/bin/ditto -xk "$ZIP_PATH" "$EXTRACT_DIR"

SRC_APP="$(find "$EXTRACT_DIR" -maxdepth 2 -name "EdgeTouch.app" -type d | head -n 1)"
if [[ -z "$SRC_APP" || ! -d "$SRC_APP" ]]; then
    echo "Error: EdgeTouch.app not found in downloaded archive." >&2
    exit 1
fi

echo "==> Installing to $DEST_APP..."
pkill -x EdgeTouch 2>/dev/null || true
sleep 0.4
rm -rf "$DEST_APP"
/usr/bin/ditto --norsrc "$SRC_APP" "$DEST_APP"
/usr/bin/xattr -cr "$DEST_APP" 2>/dev/null || true

echo "==> Launching EdgeTouch v${VERSION}..."
open "$DEST_APP"
echo "==> Done! EdgeTouch v${VERSION} is installed and running."
echo "    Tip: Enable EdgeTouch in System Settings → Privacy & Security → Accessibility for cursor suppression & key-based media scrubbing."
