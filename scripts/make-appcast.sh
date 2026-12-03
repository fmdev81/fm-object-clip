#!/bin/bash
# Writes Sparkle's appcast.xml (the update feed of the in-app updater) for one signed zip, to stdout.
# Usage: scripts/make-appcast.sh ZIP VERSION DOWNLOAD_URL [NOTES_FILE] > appcast.xml
#
#   ZIP           The notarized zip, for example build/FMObjectClip-1.2.zip
#   VERSION       Its CFBundleVersion, for example 1.2. Sparkle compares it with the running version.
#   DOWNLOAD_URL  Where the zip is, for example https://github.com/OWNER/REPO/releases/download/v1.2/FMObjectClip-1.2.zip
#   NOTES_FILE    Optional release notes (Markdown, as GitHub generates them). The list items go into the feed.
#
# Environment:
#   SPARKLE_ED_PRIVATE_KEY  The private EdDSA key: base64 of the 32-byte Ed25519 seed (generate_keys -x writes it).
#   SIGN_UPDATE             Path to Sparkle's sign_update. Default: the one SwiftPM downloaded to .build/artifacts.
#
# The release workflow uploads appcast.xml next to the zip. The app reads
# https://github.com/solutionscay/fm-object-clip/releases/latest/download/appcast.xml, so the feed is the one of
# the latest published release.
set -euo pipefail
cd "$(dirname "$0")/.."

[ $# -ge 3 ] || { sed -n '3,9p' "$0" >&2; exit 2; }
zip=$1 version=$2 url=$3 notes=${4:-}
[ -f "$zip" ] || { echo "error: $zip is missing." >&2; exit 1; }
[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ] || { echo "error: SPARKLE_ED_PRIVATE_KEY is not set." >&2; exit 1; }

sign_update=${SIGN_UPDATE:-$(find .build/artifacts -type f -path '*/bin/sign_update' 2>/dev/null | head -n 1)}
[ -x "$sign_update" ] || { echo "error: Sparkle's sign_update is missing. Run swift build first, or set SIGN_UPDATE." >&2; exit 1; }

# sign_update prints: sparkle:edSignature="..." length="..."
attributes=$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$sign_update" --ed-key-file - "$zip")
case $attributes in
  *'sparkle:edSignature="'*'length="'*) ;;
  *) echo "error: sign_update gave no signature." >&2; exit 1 ;;
esac

escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
repo_url=${url%/releases/download/*}
release_page="$repo_url/releases/tag/v$version"

# Release notes: the list items of the notes (at most 10), then a link to the release page.
items=""
if [ -n "$notes" ] && [ -f "$notes" ]; then
  items=$(grep -E '^[[:space:]]*[-*][[:space:]]+' "$notes" | head -n 10 |
    sed -E 's/^[[:space:]]*[-*][[:space:]]+//' | escape |
    sed -E -e 's/\*\*([^*]+)\*\*/<b>\1<\/b>/g' -e 's/^/        <li>/' -e 's/$/<\/li>/' || true)
fi
description="      <p>fm-object-clip $version</p>"
[ -z "$items" ] || description+=$'\n'"      <ul>"$'\n'"$items"$'\n'"      </ul>"
description+=$'\n'"      <p><a href=\"$release_page\">Release notes on GitHub</a></p>"

cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>fm-object-clip</title>
    <link>$repo_url/releases</link>
    <item>
      <title>Version $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$version</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <link>$release_page</link>
      <description><![CDATA[
$description
      ]]></description>
      <enclosure url="$url" type="application/octet-stream" $attributes/>
    </item>
  </channel>
</rss>
XML
