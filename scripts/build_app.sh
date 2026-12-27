#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="EdgeTouch"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
APPICONSET_DIR="$PROJECT_DIR/Resources/Assets.xcassets/AppIcon.appiconset"
ICONSET_TMP="$BUILD_DIR/AppIcon.iconset"
BUILD_UNIVERSAL="${BUILD_UNIVERSAL:-1}"
if [[ -z "${SIGN_IDENTITY+x}" || -z "${SIGN_IDENTITY}" ]]; then
    DETECTED_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1 || true)"
    if [[ -n "$DETECTED_ID" ]]; then
        SIGN_IDENTITY="$DETECTED_ID"
        echo "==> Auto-detected signing identity: $SIGN_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi

cd "$PROJECT_DIR"

echo "==> Building $APP_NAME (arm64 release)..."
swift build -c release --arch arm64 ${SWIFT_BUILD_EXTRA_FLAGS:-}
ARM64_BIN="$(swift build -c release --arch arm64 ${SWIFT_BUILD_EXTRA_FLAGS:-} --show-bin-path)/$APP_NAME"
if [[ ! -f "$ARM64_BIN" ]]; then
    echo "Error: arm64 binary not found at $ARM64_BIN" >&2
    exit 1
fi

mkdir -p "$BUILD_DIR"
ARM64_TMP="$BUILD_DIR/${APP_NAME}-arm64"
cp "$ARM64_BIN" "$ARM64_TMP"
FINAL_BIN="$ARM64_TMP"

if [[ "$BUILD_UNIVERSAL" == "1" ]]; then
    echo "==> Building $APP_NAME (x86_64 release for Universal Binary)..."
    if swift build -c release --arch x86_64 ${SWIFT_BUILD_EXTRA_FLAGS:-}; then
        X86_BIN="$(swift build -c release --arch x86_64 ${SWIFT_BUILD_EXTRA_FLAGS:-} --show-bin-path)/$APP_NAME"
        if [[ -f "$X86_BIN" ]]; then
            FINAL_BIN="$BUILD_DIR/${APP_NAME}-universal"
            /usr/bin/lipo -create "$ARM64_TMP" "$X86_BIN" -output "$FINAL_BIN"
            rm -f "$ARM64_TMP"
            echo "==> Combined Universal Binary (arm64 + x86_64)."
        fi
    else
        echo "==> Warning: x86_64 build unavailable; packaging arm64 binary only." >&2
    fi
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE" "$ICONSET_TMP"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$ICONSET_TMP"

cp "$FINAL_BIN" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod 755 "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
rm -f "$ARM64_TMP" "$BUILD_DIR/${APP_NAME}-universal"

# Strip any hardcoded host CommandLineTools LC_RPATH entries from both slices
while IFS= read -r rpath; do
    if [[ -n "$rpath" ]]; then
        echo "==> Removing host LC_RPATH: $rpath"
        /usr/bin/install_name_tool -delete_rpath "$rpath" "$APP_BUNDLE/Contents/MacOS/$APP_NAME" 2>/dev/null || true
    fi
done < <(otool -l "$APP_BUNDLE/Contents/MacOS/$APP_NAME" | awk '/cmd LC_RPATH/{getline; getline; sub(/^[[:space:]]*path /, ""); sub(/ \(offset.*$/, ""); if ($0 ~ /\/Library\/Developer\/CommandLineTools/) print}' | sort -u)

cp "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

# Build AppIcon.icns from AppIcon.appiconset using iconutil (with pure-Python ICNS fallback)
cp "$APPICONSET_DIR/icon_16x16.png"      "$ICONSET_TMP/icon_16x16.png"
cp "$APPICONSET_DIR/icon_16x16@2x.png"   "$ICONSET_TMP/icon_16x16@2x.png"
cp "$APPICONSET_DIR/icon_32x32.png"      "$ICONSET_TMP/icon_32x32.png"
cp "$APPICONSET_DIR/icon_32x32@2x.png"   "$ICONSET_TMP/icon_32x32@2x.png"
cp "$APPICONSET_DIR/icon_128x128.png"    "$ICONSET_TMP/icon_128x128.png"
cp "$APPICONSET_DIR/icon_128x128@2x.png" "$ICONSET_TMP/icon_128x128@2x.png"
cp "$APPICONSET_DIR/icon_256x256.png"    "$ICONSET_TMP/icon_256x256.png"
cp "$APPICONSET_DIR/icon_256x256@2x.png" "$ICONSET_TMP/icon_256x256@2x.png"
cp "$APPICONSET_DIR/icon_512x512.png"    "$ICONSET_TMP/icon_512x512.png"
cp "$APPICONSET_DIR/icon_512x512@2x.png" "$ICONSET_TMP/icon_512x512@2x.png"

if ! iconutil -c icns "$ICONSET_TMP" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" 2>/dev/null; then
    echo "==> iconutil unavailable in current environment; packing ICNS directly from PNGs..."
    python3 - "$APPICONSET_DIR" "$APP_BUNDLE/Contents/Resources/AppIcon.icns" <<'PY'
import os, struct, sys

appiconset, out_icns = sys.argv[1], sys.argv[2]
entries = [
    (b"icp4", "icon_16x16.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for ostype, filename in entries:
    with open(os.path.join(appiconset, filename), "rb") as f:
        png = f.read()
    chunks += ostype + struct.pack(">I", 8 + len(png)) + png
with open(out_icns, "wb") as f:
    f.write(b"icns" + struct.pack(">I", 8 + len(chunks)) + chunks)
PY
fi
rm -rf "$ICONSET_TMP"

# Copy all localized .lproj bundles for automatic macOS system language detection
if [[ -d "$PROJECT_DIR/Resources/Localization" ]]; then
    for lproj in "$PROJECT_DIR/Resources/Localization/"*.lproj; do
        [[ -d "$lproj" ]] && /usr/bin/ditto --norsrc "$lproj" "$APP_BUNDLE/Contents/Resources/$(basename "$lproj")"
    done
fi

# Strip all extended attributes (e.g. com.apple.provenance) and normalize permissions before signing
/usr/bin/xattr -cr "$APP_BUNDLE" 2>/dev/null || true
chmod -R u+rwX,go+rX,go-w "$APP_BUNDLE"
chmod 755 "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

ENTITLEMENTS="$PROJECT_DIR/Resources/EdgeTouch.entitlements"
CODESIGN_ARGS=(--force --deep --options runtime)
if [[ -f "$ENTITLEMENTS" ]]; then
    CODESIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
fi

if [[ "$SIGN_IDENTITY" != "-" ]]; then
    echo "==> Signing with Developer ID identity (Hardened Runtime): $SIGN_IDENTITY..."
    codesign "${CODESIGN_ARGS[@]}" --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    echo "==> Ad-hoc code signing with Hardened Runtime (set SIGN_IDENTITY='Developer ID Application: ...' for notarized distribution)..."
    codesign "${CODESIGN_ARGS[@]}" --sign - "$APP_BUNDLE"
fi

echo "==> Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "==> Checking Gatekeeper assessment (spctl)..."
SPCTL_OUT="$(spctl --assess --type execute -vv "$APP_BUNDLE" 2>&1 || true)"
echo "$SPCTL_OUT"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> Note: Ad-hoc builds are not notarized by Apple. On other Macs run:"
    echo "    xattr -cr /Applications/$APP_NAME.app"
fi

echo "==> Done! App bundle ready at: $APP_BUNDLE"
/usr/bin/lipo -info "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
