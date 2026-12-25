#!/bin/bash
# Signs a trial build so that macOS knows it as the same app as the last one.
#
#   Tools/sign-trial.sh build/TrialN/QSOPartyLogger.app
#
# Xcode signs this project ad-hoc (project.yml says why), and an ad-hoc
# signature is new with every build. The keychain then asks for the Mac
# password again, once per saved lookup password, for every trial.
#
# This signs with the Apple Development certificate in the login keychain and
# states the app's identity as "this bundle id, from this team". The next trial
# and a Developer ID release both match that, so one Always Allow covers them.
# macOS may ask once to let codesign use the certificate's key.
#
# Not for a release: Tools/release.sh signs those with Developer ID.
set -euo pipefail

APP="${1:?usage: Tools/sign-trial.sh path/to/QSOPartyLogger.app}"
TEAM_ID="3BCPP4AH2D"

[ -d "$APP" ] || { echo "No app at $APP" >&2; exit 1; }
WHO="$(codesign -dvv "$APP" 2>&1)" || true
! grep -q "^Authority=Developer ID" <<<"$WHO" \
    || { echo "$APP is a Developer ID release; leaving it alone" >&2; exit 1; }
! pgrep -f "$(cd "$APP" && pwd -P)/Contents/MacOS/" >/dev/null \
    || { echo "$APP is running; quit it first" >&2; exit 1; }

BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw -o - "$APP/Contents/Info.plist")"
IDENTITY="$(security find-identity -v -p codesigning | awk '/"Apple Development: / { print $2; exit }')"
[ -n "$IDENTITY" ] || { echo "No Apple Development certificate in the keychain" >&2; exit 1; }

REQUIREMENT="anchor apple generic and identifier \"$BUNDLE_ID\" and certificate leaf[subject.OU] = \"$TEAM_ID\""
codesign --force --sign "$IDENTITY" --timestamp=none --preserve-metadata=entitlements \
    --requirements "=designated => $REQUIREMENT" "$APP"

# Another team's certificate would sign without complaint and match nothing.
codesign --verify --strict --test-requirement "=$REQUIREMENT" "$APP"
echo "==> Signed for team $TEAM_ID: $APP"
