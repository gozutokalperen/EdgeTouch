#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 3 ]]; then
    echo "Usage: $0 <version> <build_number> <base_download_url> [release_notes]" >&2
    echo "Example: $0 1.0.1 2 https://github.com/you/EdgeTouch/releases/download/v1.0.1 \"Bug fixes and improvements\"" >&2
    exit 1
fi

VERSION="$1"
BUILD_NUMBER="$2"
BASE_URL="${3%/}"
RELEASE_NOTES="${4:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-EDGETOUCH_NOTARY}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
INFO_PLIST="$PROJECT_DIR/Resources/Info.plist"
APP_BUNDLE="$PROJECT_DIR/build/EdgeTouch.app"
RELEASE_DIR="$PROJECT_DIR/build/release"

# Auto-detect Developer ID Application certificate unless explicitly provided
if [[ -z "${SIGN_IDENTITY+x}" || -z "${SIGN_IDENTITY}" ]]; then
    DETECTED_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1 || true)"
    if [[ -n "$DETECTED_ID" ]]; then
        SIGN_IDENTITY="$DETECTED_ID"
        echo "==> Auto-detected Developer ID: $SIGN_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi
export SIGN_IDENTITY

echo "==> Updating Info.plist to version $VERSION ($BUILD_NUMBER)..."
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$INFO_PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$INFO_PLIST"

echo "==> Building EdgeTouch.app..."
"$SCRIPT_DIR/build_app.sh"

ARCHS="$(/usr/bin/lipo -archs "$APP_BUNDLE/Contents/MacOS/EdgeTouch" 2>/dev/null || echo "arm64")"
if [[ "$ARCHS" == *"x86_64"* && "$ARCHS" == *"arm64"* ]]; then
    ARCH_TAG="universal"
else
    ARCH_TAG="arm64"
fi

ZIP_NAME="EdgeTouch-${VERSION}-${ARCH_TAG}.zip"
ZIP_PATH="$RELEASE_DIR/$ZIP_NAME"
APPCAST_PATH="$RELEASE_DIR/appcast.json"
APPCAST_XML_PATH="$RELEASE_DIR/appcast.xml"
ROOT_APPCAST_XML_PATH="$PROJECT_DIR/appcast.xml"

echo "==> Packaging update archive $ZIP_PATH..."
rm -rf "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

if [[ "$SIGN_IDENTITY" != "-" && "$SKIP_NOTARIZE" != "1" ]]; then
    echo "==> Notarizing release archive with profile '$NOTARY_PROFILE'..."
    xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    echo "==> Stapling EdgeTouch.app & re-archiving final release ZIP..."
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"
    rm -f "$ZIP_PATH"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
fi

SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
ZIP_LENGTH="$(stat -f%z "$ZIP_PATH")"
PUB_DATE="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
PUB_DATE_RFC2822="$(LC_ALL=C date -u +"%a, %d %b %Y %H:%M:%S +0000")"
DOWNLOAD_URL="${BASE_URL}/${ZIP_NAME}"

python3 - "$APPCAST_PATH" "$APPCAST_XML_PATH" "$ROOT_APPCAST_XML_PATH" "$VERSION" "$BUILD_NUMBER" "$PUB_DATE" "$PUB_DATE_RFC2822" "$DOWNLOAD_URL" "$SHA256" "$ZIP_LENGTH" "$RELEASE_NOTES" <<'PY'
import html, json, sys

out_json, out_xml, root_xml, version, build_str, pub_date, pub_date_rfc, download_url, sha256, zip_length, notes = sys.argv[1:]
manifest = {
    "version": version,
    "build": int(build_str),
    "pubDate": pub_date,
    "minMacOSVersion": "13.0",
    "downloadURL": download_url,
    "sha256": sha256,
    "releaseNotes": notes,
}
with open(out_json, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2, ensure_ascii=False)
    f.write("\n")

safe_notes = html.escape(notes or f"EdgeTouch v{version}")
xml_content = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>EdgeTouch Updates</title>
    <link>https://github.com/gozutokalperen/EdgeTouch</link>
    <description>Most recent releases of EdgeTouch by GOZUTOK INSTRUMENTS &amp; SOLUTIONS CO.</description>
    <language>en</language>
    <item>
      <title>EdgeTouch {html.escape(version)}</title>
      <pubDate>{html.escape(pub_date_rfc)}</pubDate>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:version>{html.escape(build_str)}</sparkle:version>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{safe_notes}]]></description>
      <enclosure url="{html.escape(download_url)}" length="{html.escape(zip_length)}" type="application/octet-stream" sparkle:sha256="{html.escape(sha256)}" />
    </item>
  </channel>
</rss>
"""
for path in (out_xml, root_xml):
    with open(path, "w", encoding="utf-8") as f:
        f.write(xml_content)
PY

echo ""
echo "==> Release artifacts ready in $RELEASE_DIR:"
echo "    - $ZIP_PATH"
echo "    - $APPCAST_PATH"
echo "    - $APPCAST_XML_PATH (also updated $ROOT_APPCAST_XML_PATH)"
echo "    - SHA-256: $SHA256"
echo ""
echo "Next steps:"
echo "  1. Upload $ZIP_NAME and appcast.json to your HTTPS host or GitHub Release."
echo "  2. Paste the public HTTPS URL of appcast.json into EdgeTouch Settings → Software Updates."
echo "  3. Optionally run ./scripts/sign_and_package.sh to generate a fresh signed/notarized DMG."
