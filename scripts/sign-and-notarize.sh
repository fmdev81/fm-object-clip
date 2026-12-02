#!/bin/zsh
# Signs build/FMObjectClip.app with a Developer ID, notarizes it, and zips it: build/FMObjectClip-<version>.zip
# Run scripts/make-app.sh first. CI (.github/workflows/release.yml) and a local release use this same script.
#
# Environment:
#   APPLE_SIGNING_IDENTITY  The Developer ID Application identity: its name or its SHA-1 hash.
#                           With no identity, the app keeps the ad hoc signature of make-app.sh and is only zipped.
#   APPLE_ID, APPLE_PASSWORD (an app-specific password), APPLE_TEAM_ID
#                           With all three and an identity, the zip goes to the notary service and the app is stapled.
#
# The identity must be in a keychain in the search list. The script does not change any keychain.
# Usage: scripts/sign-and-notarize.sh   (from any folder)
set -euo pipefail
cd "${0:A:h}/.."
app=build/FMObjectClip.app
[ -d "$app" ] || { echo "error: $app is missing. Run scripts/make-app.sh first." >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
zip=build/FMObjectClip-$version.zip
identity=${APPLE_SIGNING_IDENTITY:-}

if [ -z "$identity" ]; then
  echo "warning: APPLE_SIGNING_IDENTITY is not set. The app keeps its ad hoc signature and is not notarized." >&2
else
  # Inner code first, then the bundle. Hardened runtime (--options runtime) and a secure timestamp are what
  # the notary service requires. The app needs no entitlements: the pasteboard and file access are not
  # limited by the hardened runtime.
  codesign --force --options runtime --timestamp --sign "$identity" \
    --identifier com.solutionscay.fm-object-clip.cli "$app/Contents/MacOS/fm-object-clip-cli"
  codesign --force --options runtime --timestamp --sign "$identity" "$app/Contents/MacOS/FMObjectClip"
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
  # The copy in build/bin/ gets the same signed binary.
  cp "$app/Contents/MacOS/fm-object-clip-cli" build/bin/fm-object-clip-cli
fi

rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

if [ -n "$identity" ] && [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_PASSWORD:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
  xcrun notarytool submit "$zip" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" --wait \
    --output-format json > build/notarize.json || { cat build/notarize.json >&2; exit 1; }
  cat build/notarize.json
  notary_status=$(/usr/bin/plutil -extract status raw build/notarize.json)
  if [ "$notary_status" != "Accepted" ]; then
    id=$(/usr/bin/plutil -extract id raw build/notarize.json)
    xcrun notarytool log "$id" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" >&2 || true
    echo "error: notarization status is $notary_status." >&2
    exit 1
  fi
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  # Zip again, so that the zip holds the stapled ticket.
  rm -f "$zip"
  ditto -c -k --keepParent "$app" "$zip"
  spctl -a -vv "$app"
elif [ -n "$identity" ]; then
  echo "warning: APPLE_ID, APPLE_PASSWORD or APPLE_TEAM_ID is not set. The app is signed but not notarized." >&2
fi

# The ad hoc app of make-app.sh does not pass a strict check (its resources are not sealed), so check only a signed app.
[ -z "$identity" ] || codesign --verify --strict --deep -vv "$app"
echo "zip: ${PWD}/$zip"
