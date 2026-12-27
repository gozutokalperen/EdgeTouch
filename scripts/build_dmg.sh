#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="EdgeTouch"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Resources/Info.plist")"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
STAGE_DIR="$BUILD_DIR/dmg_stage"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "==> $APP_BUNDLE not found; building app bundle first..."
    "$SCRIPT_DIR/build_app.sh"
fi

ARCHS="$(/usr/bin/lipo -archs "$APP_BUNDLE/Contents/MacOS/$APP_NAME" 2>/dev/null || echo "arm64")"
if [[ "$ARCHS" == *"x86_64"* && "$ARCHS" == *"arm64"* ]]; then
    ARCH_TAG="universal"
else
    ARCH_TAG="arm64"
fi
DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION-$ARCH_TAG.dmg"

echo "==> Preparing DMG staging directory..."
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"
/usr/bin/ditto --norsrc "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
/usr/bin/xattr -cr "$STAGE_DIR/$APP_NAME.app" 2>/dev/null || true
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/KURULUM - INSTALL.txt" <<'TXT'
EdgeTouch — Kurulum / Installation
===================================

[TR]
1. EdgeTouch.app simgesini Applications (Uygulamalar) klasörüne sürükleyin.
2. Başka bir Mac'te macOS "hasar görmüş / doğrulanamıyor" uyarısı verirse
   (uygulama Developer ID ile değil ad-hoc imzalanmışsa), Terminal'i açıp şu komutu çalıştırın:

       xattr -cr /Applications/EdgeTouch.app

   veya Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç" seçeneğini kullanın.
3. Kenar kaydırma sırasında imleci dondurmak ve tuş tabanlı medya sarma için:
   Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik → EdgeTouch'ı açın.
Not: Başka bilgisayarlara her zaman doğrudan .app klasörünü değil, bu .dmg veya .zip dosyasını gönderin.

[EN]
1. Drag EdgeTouch.app into the Applications folder.
2. If another Mac shows a Gatekeeper "damaged / cannot be verified" warning
   (when distributed with an ad-hoc signature instead of Developer ID), run in Terminal:

       xattr -cr /Applications/EdgeTouch.app

   or allow it in System Settings → Privacy & Security → "Open Anyway".
3. For cursor suppression and key-based media scrubbing, enable EdgeTouch in:
   System Settings → Privacy & Security → Accessibility.

GOZUTOK INSTRUMENTS & SOLUTIONS CO.
TXT

echo "==> Creating compressed HFS+ UDZO disk image at $DMG_PATH..."
/usr/bin/xattr -cr "$STAGE_DIR" 2>/dev/null || true
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE_DIR" -fs HFS+ -ov -format UDZO "$DMG_PATH"

echo "==> Cleaning up staging directory..."
rm -rf "$STAGE_DIR"

echo "==> Done! DMG ready at: $DMG_PATH"
