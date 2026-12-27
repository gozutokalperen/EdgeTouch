#!/usr/bin/env bash
set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-EDGETOUCH_NOTARY}"

echo "==> Checking installed Developer ID Application certificates..."
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" || true)"

if [[ -z "$IDENTITIES" ]]; then
    echo ""
    echo "No 'Developer ID Application' certificate found in Keychain."
    echo ""
    echo "Follow these steps once:"
    echo "  1. Open Keychain Access -> Certificate Assistant -> Request a Certificate From a Certificate Authority..."
    echo "     Save the CSR file to disk (leave CA Email empty, choose 'Saved to disk')."
    echo "  2. Go to https://developer.apple.com/account/resources/certificates/add"
    echo "     Select 'Developer ID Application', upload your CSR, download the .cer file, and double-click it to install."
    echo "  3. Re-run this script: ./scripts/setup_notarization.sh"
    exit 1
fi

echo "$IDENTITIES"
echo ""
echo "==> Checking notarytool keychain profile '$NOTARY_PROFILE'..."
if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "OK: Profile '$NOTARY_PROFILE' is configured and working."
    echo "Run ./scripts/sign_and_package.sh to build, sign, notarize & staple your DMG!"
    exit 0
fi

echo "Profile '$NOTARY_PROFILE' is not configured yet."
echo "Create an App-Specific Password at https://account.apple.com/account/manage -> App-Specific Passwords."
echo ""
read -r -p "Apple ID email: " APPLE_ID
read -r -p "Team ID (10 characters, shown in certificate parentheses): " TEAM_ID
read -r -s -p "App-Specific Password (xxxx-xxxx-xxxx-xxxx): " APP_PASS
echo ""

xcrun notarytool store-credentials "$NOTARY_PROFILE" \
    --apple-id "$APPLE_ID" \
    --team-id "$TEAM_ID" \
    --password "$APP_PASS"

echo ""
echo "==> Done! Verifying credentials..."
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" | head -n 10
echo ""
echo "Ready! Run: ./scripts/sign_and_package.sh"
