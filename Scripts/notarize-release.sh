#!/bin/zsh
set -euo pipefail

# Submits the Developer ID signed Nous Browser.app to Apple's notarization service,
# staples the notarization ticket to the app bundle, packages the release DMG & ZIP
# (so both archives contain the exact same stapled app bundle), notarizes & staples
# the DMG container as well, updates SHA256SUMS.txt, and verifies Gatekeeper status.

PROJECT_DIR="${0:A:h:h}"
APP_NAME="Nous Browser.app"
BUILT_APP="${NOUS_BUILD_APP_DIR:-$PROJECT_DIR/build/$APP_NAME}"
NOTARY_PROFILE="${NOUS_NOTARY_PROFILE:-nous-notary}"
DIST_DIR="$PROJECT_DIR/dist"

[[ -d "$BUILT_APP" ]] || { print -u2 "Built app not found: $BUILT_APP"; exit 1; }

WORK_DIR="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/nous-notarize.XXXXXX")"
trap '/bin/rm -rf "$WORK_DIR"' EXIT

STAGE_APP="$WORK_DIR/$APP_NAME"
/usr/bin/ditto --norsrc --noextattr "$BUILT_APP" "$STAGE_APP"
/usr/bin/chflags -R nohidden "$STAGE_APP" 2>/dev/null || true

/usr/bin/codesign --verify --deep --strict "$STAGE_APP"
zsh "$PROJECT_DIR/Scripts/verify-release-identity.sh" "$STAGE_APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$STAGE_APP/Contents/Info.plist")"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$STAGE_APP/Contents/Info.plist")"
print "Submitting Nous Browser $VERSION ($BUILD_NUM) for Apple Notarization (profile: $NOTARY_PROFILE)…"

SUBMIT_ZIP="$WORK_DIR/Nous-Browser-$VERSION-notary.zip"
/usr/bin/ditto -c -k --keepParent --noextattr --norsrc "$STAGE_APP" "$SUBMIT_ZIP"

NOTARY_EXTRA=()
if [[ "${NOUS_NOTARY_NO_S3_ACCEL:-0}" == 1 ]]; then
    NOTARY_EXTRA+=(--no-s3-acceleration)
fi

/usr/bin/xcrun notarytool submit "$SUBMIT_ZIP" \
    --keychain-profile "$NOTARY_PROFILE" \
    "${NOTARY_EXTRA[@]}" \
    --wait

print "Stapling notarization ticket to $APP_NAME…"
/usr/bin/xcrun stapler staple -v "$STAGE_APP"
/usr/bin/xcrun stapler validate "$STAGE_APP"
/usr/sbin/spctl -a -vvv -t exec "$STAGE_APP"

# Persist the stapled app back to build/Nous Browser.app so local installs get the ticket too.
rm -rf "$BUILT_APP"
/usr/bin/ditto --norsrc --noextattr "$STAGE_APP" "$BUILT_APP"
/usr/bin/chflags -R nohidden "$BUILT_APP" 2>/dev/null || true

print "Packaging verified DMG & ZIP with stapled app…"
NOUS_BUILD_APP_DIR="$STAGE_APP" zsh "$PROJECT_DIR/Scripts/package-release.sh" --for-github

DMG_PATH="$DIST_DIR/Nous-Browser-$VERSION-macOS-arm64.dmg"
ZIP_PATH="$DIST_DIR/Nous-Browser-$VERSION-macOS-arm64.zip"

TEAM="$(/usr/libexec/PlistBuddy -c 'Print :NousStableStorageTeam' "$STAGE_APP/Contents/Info.plist")"
DEV_ID="$(/usr/bin/security find-identity -v -p codesigning |
    /usr/bin/awk -v team="$TEAM" '/"Developer ID Application: / && index($0, "(" team ")\"") && !found { print $2; found=1 }')"
[[ -n "$DEV_ID" ]] || { print -u2 "Developer ID Application identity not found for team $TEAM"; exit 1; }

print "Signing DMG container with Developer ID ($DEV_ID)…"
/usr/bin/codesign --force --sign "$DEV_ID" --timestamp "$DMG_PATH"

print "Submitting DMG container for Apple Notarization…"
/usr/bin/xcrun notarytool submit "$DMG_PATH" \
    --keychain-profile "$NOTARY_PROFILE" \
    "${NOTARY_EXTRA[@]}" \
    --wait
/usr/bin/xcrun stapler staple -v "$DMG_PATH"
/usr/bin/xcrun stapler validate "$DMG_PATH"
/usr/sbin/spctl -a -vvv -t open --context context:primary-signature "$DMG_PATH"

print "Refreshing SHA256SUMS.txt after stapling DMG…"
(
    cd "$DIST_DIR"
    /usr/bin/shasum -a 256 "$(basename "$DMG_PATH")" "$(basename "$ZIP_PATH")" > SHA256SUMS.txt
)
cat "$DIST_DIR/SHA256SUMS.txt"
print "Notarized and verified Nous Browser $VERSION ($BUILD_NUM) successfully."
