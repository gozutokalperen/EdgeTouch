#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/EdgeTouch.app"
NOTARY_PROFILE="${NOTARY_PROFILE:-EDGETOUCH_NOTARY}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"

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

echo "==> Step 1/4: Building & Hardened-Runtime signing EdgeTouch.app..."
"$SCRIPT_DIR/build_app.sh"

echo "==> Step 2/4: Verifying signature & entitlements..."
codesign -dv --verbose=2 "$APP_BUNDLE" 2>&1 | grep -E "Identifier|Format|CodeDirectory|Signature|TeamIdentifier" || true
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$SIGN_IDENTITY" != "-" && "$SKIP_NOTARIZE" != "1" ]]; then
    echo "==> Step 3/4: Notarizing & stapling EdgeTouch.app with profile '$NOTARY_PROFILE'..."
    TMP_APP_ZIP="$BUILD_DIR/EdgeTouch-notarize-tmp.zip"
    rm -f "$TMP_APP_ZIP"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$TMP_APP_ZIP"
    xcrun notarytool submit "$TMP_APP_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    rm -f "$TMP_APP_ZIP"
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"

    echo "==> Step 4/4: Packaging, signing, notarizing & stapling DMG..."
    "$SCRIPT_DIR/build_dmg.sh"
    VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Resources/Info.plist")"
    ARCHS="$(/usr/bin/lipo -archs "$APP_BUNDLE/Contents/MacOS/EdgeTouch" 2>/dev/null || echo "arm64")"
    if [[ "$ARCHS" == *"x86_64"* && "$ARCHS" == *"arm64"* ]]; then
        ARCH_TAG="universal"
    else
        ARCH_TAG="arm64"
    fi
    DMG_PATH="$BUILD_DIR/EdgeTouch-${VERSION}-${ARCH_TAG}.dmg"
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"

    echo "==> Final Gatekeeper verification..."
    spctl --assess --type execute -vv "$APP_BUNDLE"
    spctl --assess --type open --context context:primary-signature -vv "$DMG_PATH"
    echo "==> Done! Fully signed, notarized & stapled: $DMG_PATH"
else
    echo "==> Step 3/4: Skipping Apple notarization (no Developer ID installed or SKIP_NOTARIZE=1)."
    spctl --assess --type execute -vv "$APP_BUNDLE" 2>&1 || true

    echo "==> Step 4/4: Packaging Universal DMG..."
    "$SCRIPT_DIR/build_dmg.sh"

    echo ""
    echo "==> Packaging complete (ad-hoc build)."
    echo "    To eliminate Gatekeeper warnings permanently, run:"
    echo "      ./scripts/setup_notarization.sh"
    echo "    For temporary ad-hoc testing on another Mac, after dragging to /Applications run:"
    echo "      xattr -cr /Applications/EdgeTouch.app"
fi
