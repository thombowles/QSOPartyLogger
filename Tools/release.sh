#!/bin/bash
# Builds a release that updates itself: the DMG, and the signed feed that
# tells installed copies about it. Publishes nothing — it prints what to do.
#
#   Tools/release.sh notes.md [output-dir]
#
# Signing: Xcode signs the app with a Developer ID certificate that Apple
# keeps (nothing in this keychain) and sends it to Apple's notary service,
# through the account in Xcode › Settings › Accounts. No password is typed or
# stored here. If that fails the script stops: it never falls back. ADHOC=1
# asks for the old ad-hoc signature, for a trial without the network.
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
TEAM_ID="3BCPP4AH2D"
ADHOC="${ADHOC:-}"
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
ARCHIVE="$STAGE/QSOPartyLogger.xcarchive"
APP="$ARCHIVE/Products/Applications/QSOPartyLogger.app"
mkdir -p "$(dirname "$APP")"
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

if [ -n "$ADHOC" ]; then echo "==> Signing (ad-hoc)"; else echo "==> Signing (Developer ID)"; fi
codesign -d --entitlements "$STAGE/entitlements.plist" --xml "$DERIVED/Build/Products/Release/QSOPartyLogger.app" 2>/dev/null
if [ -n "$ADHOC" ]; then
    codesign --force --sign - --entitlements "$STAGE/entitlements.plist" "$APP"
else
    # Hardened runtime first: notarization needs it, and the export keeps it.
    codesign --force --sign - -o runtime --entitlements "$STAGE/entitlements.plist" "$APP"
    plutil -create xml1 "$ARCHIVE/Info.plist"
    plutil -insert ArchiveVersion -integer 2 "$ARCHIVE/Info.plist"
    plutil -insert CreationDate -date "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$ARCHIVE/Info.plist"
    plutil -insert Name -string QSOPartyLogger "$ARCHIVE/Info.plist"
    plutil -insert SchemeName -string QSOPartyLogger "$ARCHIVE/Info.plist"
    plutil -insert ApplicationProperties -xml "<dict>
        <key>ApplicationPath</key><string>Applications/QSOPartyLogger.app</string>
        <key>Architectures</key><array><string>arm64</string><string>x86_64</string></array>
        <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
        <key>CFBundleShortVersionString</key><string>$VERSION</string>
        <key>CFBundleVersion</key><string>$BUILD</string>
        <key>SigningIdentity</key><string>-</string>
        <key>Team</key><string>$TEAM_ID</string></dict>" "$ARCHIVE/Info.plist"
    plutil -create xml1 "$STAGE/export.plist"
    plutil -insert method -string developer-id "$STAGE/export.plist"
    plutil -insert destination -string upload "$STAGE/export.plist"
    plutil -insert signingStyle -string automatic "$STAGE/export.plist"
    plutil -insert teamID -string "$TEAM_ID" "$STAGE/export.plist"
    xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$STAGE/upload" \
        -exportOptionsPlist "$STAGE/export.plist" -allowProvisioningUpdates >build/release-sign.log 2>&1 \
        || { grep -E 'error' build/release-sign.log >&2; echo "Not signed; see build/release-sign.log" >&2; exit 1; }

    echo "==> Waiting for Apple to notarize it"
    APP="$STAGE/notarized/QSOPartyLogger.app"
    for _ in $(seq 1 60); do
        sleep 20
        rm -rf "$STAGE/notarized"
        ! xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$STAGE/notarized" \
            >build/release-notary.log 2>&1 || break
    done
    [ -d "$APP" ] || { tail -5 build/release-notary.log >&2; echo "Not notarized after 20 minutes" >&2; exit 1; }
    PLIST="$APP/Contents/Info.plist"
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

if [ -z "$ADHOC" ]; then
    WHO="$(codesign -dvv "$APP" 2>&1)"
    grep -q "^Authority=Developer ID Application: .*($TEAM_ID)" <<<"$WHO" || { echo "Not signed with team $TEAM_ID's Developer ID" >&2; exit 1; }
    xcrun stapler validate -q "$APP"
    spctl -a "$APP"
fi

echo "==> Packaging"
mkdir -p "$STAGE/dmg" "$STAGE/feed"
mv "$APP" "$STAGE/dmg/"
ln -s /Applications "$STAGE/dmg/Applications"
DMG="$STAGE/feed/KE5CW-Contest-Logger.dmg"
hdiutil create -volname "KE5CW Contest Logger" -srcfolder "$STAGE/dmg" -ov -format UDZO -quiet "$DMG"
cp "$NOTES" "$STAGE/feed/KE5CW-Contest-Logger.md"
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
echo "      \"$OUT/KE5CW-Contest-Logger.dmg\" \"$OUT/appcast.xml\""
