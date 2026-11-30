#!/bin/sh
# Builds build/Downmix51.app (menu-bar router) with the 6-channel "Downmix51" driver embedded inside it.
# Universal (Apple Silicon + Intel), hardened runtime.
#
#   ./build.sh                          ad-hoc signed, for this Mac
#   SIGN_ID="Developer ID Application: …" ./build.sh    signed for distribution (release.sh does this)
#   APP_ARCH=arm64 ./build.sh           app for one architecture only (faster)
set -eu
cd "$(dirname "$0")"

SIGN_ID="${SIGN_ID:--}"
APP_ARCHS="${APP_ARCH:-arm64 x86_64}"

# Hardened runtime always; a secure timestamp only with a real certificate (ad-hoc can't have one).
SIGN_OPTS="--force --options runtime"
[ "$SIGN_ID" = "-" ] || SIGN_OPTS="$SIGN_OPTS --timestamp"

BUILD=build
rm -rf "$BUILD/Downmix51.driver" "$BUILD/Downmix51.app" "$BUILD/obj"
mkdir -p "$BUILD/obj"

echo "==> Driver (6 channels / 5.1)"
DRV="$BUILD/Downmix51.driver"
mkdir -p "$DRV/Contents/MacOS" "$DRV/Contents/Resources"
clang -bundle -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 \
    -Wno-format-extra-args -Wno-unused-but-set-variable \
    -DkNumber_Of_Channels=6 \
    -framework CoreAudio -framework CoreFoundation -framework Accelerate \
    driver/BlackHole.c -o "$DRV/Contents/MacOS/Downmix51"
cp driver/Info.plist "$DRV/Contents/Info.plist"
cp driver/BlackHole.icns "$DRV/Contents/Resources/"
# shellcheck disable=SC2086
codesign $SIGN_OPTS --sign "$SIGN_ID" "$DRV"

echo "==> App ($APP_ARCHS)"
APP="$BUILD/Downmix51.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SLICES=""
for arch in $APP_ARCHS; do
    swiftc -O -swift-version 5 -parse-as-library \
        -target "$arch-apple-macos13.0" \
        app/Sources/*.swift -o "$BUILD/obj/Downmix51-$arch"
    SLICES="$SLICES $BUILD/obj/Downmix51-$arch"
done
# shellcheck disable=SC2086
lipo -create $SLICES -output "$APP/Contents/MacOS/Downmix51"
rm -rf "$BUILD/obj"
cp app/Info.plist "$APP/Contents/Info.plist"
cp -R "$DRV" "$APP/Contents/Resources/"     # the app installs this itself on first launch
# The entitlement lets the hardened-runtime app read audio input (the virtual device).
# shellcheck disable=SC2086
codesign $SIGN_OPTS --entitlements app/Downmix51.entitlements --sign "$SIGN_ID" "$APP"

codesign --verify --deep --strict "$APP"
echo "==> Done: $DRV and $APP (signed: $SIGN_ID)"
