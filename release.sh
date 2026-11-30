#!/bin/sh
# Builds a Developer ID–signed, notarized and stapled build/release/Downmix51-<version>.dmg.
# The version comes from CFBundleShortVersionString in app/Info.plist.
#
# One-time setup (see README → Releasing):
#   1. A "Developer ID Application" certificate in your keychain (Xcode → Settings → Accounts).
#   2. xcrun notarytool store-credentials downmix51-notary --apple-id <Apple ID> --team-id <Team ID>
#
# Overrides: SIGN_ID="Developer ID Application: …"  NOTARY_PROFILE=<name>
set -eu
cd "$(dirname "$0")"

PROFILE="${NOTARY_PROFILE:-downmix51-notary}"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"

if [ -z "$SIGN_ID" ]; then
    echo "error: no 'Developer ID Application' certificate in the keychain." >&2
    echo "       Xcode → Settings → Accounts → (team) → Manage Certificates → + → Developer ID Application" >&2
    exit 1
fi
if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    echo "error: notarytool profile '$PROFILE' not found. Create it with:" >&2
    echo "       xcrun notarytool store-credentials $PROFILE --apple-id <Apple ID> --team-id <Team ID>" >&2
    exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' app/Info.plist)
OUT=build/release
APP=build/Downmix51.app
DMG="$OUT/Downmix51-$VERSION.dmg"

# Submits a file, waits, and fails with Apple's log if it wasn't accepted.
notarize() {
    echo "    submitting $(basename "$1") (usually 1–5 minutes)…"
    result=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format plist)
    status=$(printf '%s' "$result" | plutil -extract status raw -o - -)
    id=$(printf '%s' "$result" | plutil -extract id raw -o - -)
    echo "    $status ($id)"
    if [ "$status" != "Accepted" ]; then
        xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
        exit 1
    fi
}

echo "==> Building $VERSION, signed by: $SIGN_ID"
SIGN_ID="$SIGN_ID" ./build.sh

rm -rf "$OUT"
mkdir -p "$OUT"

# Notarize the app on its own first so it carries its own stapled ticket, even when copied
# out of the DMG and used offline.
echo "==> Notarizing the app"
ditto -c -k --keepParent "$APP" "$OUT/Downmix51.zip"
notarize "$OUT/Downmix51.zip"
rm "$OUT/Downmix51.zip"
xcrun stapler staple "$APP"

echo "==> Building the DMG"
STAGE="$OUT/stage"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Downmix51 $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

echo "==> Notarizing the DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"

echo "==> Gatekeeper check"
spctl --assess --type execute --verbose=2 "$APP"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

echo "==> Done: $DMG"
