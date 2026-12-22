#!/bin/bash
# Builds a release that updates itself: the DMG, and the signed feed that
# tells installed copies about it. Publishes nothing — it prints what to do.
#
#   Tools/release.sh notes.md [output-dir]
#
# Signing: with a "Developer ID Application" certificate in the keychain the
# app is signed with it and notarized, using the notarytool profile
# QSOPartyLogger. Without one it is ad-hoc signed, as releases have always
# been: updates still install, but macOS asks for its permissions again.
#
# The feed is signed with the EdDSA key in the login keychain, account
# QSOPartyLogger. macOS may ask to let the tool read it; that is expected.
set -euo pipefail

cd "$(dirname "$0")/.."
NOTES="${1:?usage: Tools/release.sh notes.md [output-dir]}"
[ -s "$NOTES" ] || { echo "No release notes at $NOTES" >&2; exit 1; }

# For the updater's own bench test only: another id, version or feed, and a
# throwaway key (TEST_KEY_FILE, with its public half in TEST_PUBLIC_KEY) so the
# real one is not touched. A throwaway key is refused for the real app.
BUNDLE_ID="${BUNDLE_ID:-org.b5n.QSOPartyLogger}"
REPO_URL="${REPO_URL:-https://github.com/thombowles/QSOPartyLogger/releases}"
FEED_URL="${FEED_URL:-$REPO_URL/latest/download/appcast.xml}"
NOTARY_PROFILE="QSOPartyLogger"
KEY_ACCOUNT="QSOPartyLogger"
KEY=(--account "$KEY_ACCOUNT")
if [ -n "${TEST_KEY_FILE:-}" ]; then
    [ "$BUNDLE_ID" != "org.b5n.QSOPartyLogger" ] || { echo "A test key needs a test BUNDLE_ID" >&2; exit 1; }
    KEY=(--ed-key-file "$TEST_KEY_FILE")
fi

VERSION="$(awk '$1 == "MARKETING_VERSION:" { print $2 }' project.yml)"
BUILD="$(awk '$1 == "CURRENT_PROJECT_VERSION:" { print $2 }' project.yml)"
grep -q "CFBundleShortVersionString: \"$VERSION\"" project.yml && grep -q "CFBundleVersion: \"$BUILD\"" project.yml \
    || { echo "project.yml states two versions; make them agree" >&2; exit 1; }
VERSION="${TEST_VERSION:-$VERSION}"
BUILD="${TEST_BUILD:-$BUILD}"
DOWNLOAD_PREFIX="${DOWNLOAD_PREFIX:-$REPO_URL/download/v$VERSION/}"
OUT="${2:-build/release-v$VERSION}"
DERIVED="$PWD/build/release-derived"

[ ! -e "$OUT" ] || { echo "$OUT already exists; move it away first" >&2; exit 1; }
! pgrep -x xcodebuild >/dev/null || { echo "Another xcodebuild is running; try again when it is done" >&2; exit 1; }

IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"

echo "==> Building $VERSION ($BUILD)"
xcodegen generate >/dev/null
mkdir -p build
xcodebuild -project QSOPartyLogger.xcodeproj -scheme QSOPartyLogger \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED" build \
    PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" UPDATE_FEED_URL="$FEED_URL" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO >build/release-build.log 2>&1 \
    || { grep -E 'error:' build/release-build.log >&2; exit 1; }
SPARKLE_BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/QSOPartyLogger.app"
ditto "$DERIVED/Build/Products/Release/QSOPartyLogger.app" "$APP"
PLIST="$APP/Contents/Info.plist"
if [ -n "${TEST_VERSION:-}${TEST_BUILD:-}" ]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
    plutil -replace CFBundleVersion -string "$BUILD" "$PLIST"
fi

if [ -n "${TEST_KEY_FILE:-}" ]; then
    plutil -replace SUPublicEDKey -string "$TEST_PUBLIC_KEY" "$PLIST"
    # The bench feed is plain HTTP from this Mac.
    plutil -replace NSAppTransportSecurity.NSAllowsLocalNetworking -bool YES "$PLIST"
fi

echo "==> Signing (${IDENTITY:-ad-hoc})"
codesign -d --entitlements "$STAGE/entitlements.plist" --xml "$DERIVED/Build/Products/Release/QSOPartyLogger.app" 2>/dev/null
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
if [ -n "$IDENTITY" ]; then
    # Inside out, never --deep. Order and flags are Sparkle's own
    # (sparkle-project.org/documentation/sandboxing).
    SIGN=(codesign --force --timestamp -o runtime --sign "$IDENTITY")
    "${SIGN[@]}" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
    "${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
    "${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
    "${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
    "${SIGN[@]}" "$SPARKLE"
    "${SIGN[@]}" --entitlements "$STAGE/entitlements.plist" "$APP"
else
    codesign --force --sign - --entitlements "$STAGE/entitlements.plist" "$APP"
fi

echo "==> Checking what will ship"
codesign --verify --deep --strict "$APP"
expect() {
    local got; got="$(plutil -extract "$1" raw -o - "$PLIST")"
    [ "$got" = "$2" ] || { echo "$1 is '$got', not '$2'" >&2; exit 1; }
}
expect CFBundleIdentifier "$BUNDLE_ID"
expect CFBundleShortVersionString "$VERSION"
expect CFBundleVersion "$BUILD"
expect SUFeedURL "$FEED_URL"
# The keychain's key, or installed copies would refuse the update.
expect SUPublicEDKey "${TEST_PUBLIC_KEY:-$("$SPARKLE_BIN/generate_keys" --account "$KEY_ACCOUNT" -p)}"
SIGNED="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)"
grep -q "$BUNDLE_ID-spks" <<<"$SIGNED" || { echo "The installer entitlement is missing" >&2; exit 1; }
! grep -q get-task-allow <<<"$SIGNED" || { echo "This is a debuggable build" >&2; exit 1; }

if [ -n "$IDENTITY" ]; then
    echo "==> Notarizing"
    ditto -c -k --keepParent "$APP" "$STAGE/notarize.zip"
    xcrun notarytool submit "$STAGE/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    spctl -a -vv "$APP"
fi

echo "==> Packaging"
mkdir -p "$STAGE/dmg" "$STAGE/feed"
mv "$APP" "$STAGE/dmg/"
ln -s /Applications "$STAGE/dmg/Applications"
DMG="$STAGE/feed/QSOPartyLogger.dmg"
hdiutil create -volname "QSO Party Logger" -srcfolder "$STAGE/dmg" -ov -format UDZO -quiet "$DMG"
[ -z "$IDENTITY" ] || codesign --force --timestamp --sign "$IDENTITY" "$DMG"
cp "$NOTES" "$STAGE/feed/QSOPartyLogger.md"
"$SPARKLE_BIN/generate_appcast" "${KEY[@]}" --embed-release-notes --maximum-deltas 0 \
    --download-url-prefix "$DOWNLOAD_PREFIX" "$STAGE/feed"
"$SPARKLE_BIN/sign_update" "${KEY[@]}" --verify "$STAGE/feed/appcast.xml"

mkdir -p "$OUT"
mv "$DMG" "$STAGE/feed/appcast.xml" "$OUT/"
echo "==> Done: $OUT"
echo
echo "To publish, once it has been tried. Both files, every time: a latest"
echo "release without appcast.xml stops every installed copy from checking."
echo
echo "  gh release create v$VERSION --title \"v$VERSION\" --notes-file \"$NOTES\" \\"
echo "      \"$OUT/QSOPartyLogger.dmg\" \"$OUT/appcast.xml\""
