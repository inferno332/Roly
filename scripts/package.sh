#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds dist/Roly.app, packs it as a zip and a DMG for a GitHub release,
# and writes appcast.xml for Sparkle. Usage: scripts/package.sh [release-notes.html]
# With SIGN_IDENTITY="Developer ID Application: …", Apple checks both files (notarization). That needs
# NOTARY_PROFILE, a name saved once with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")/.."
notes="${1:-}"
notarizes=false
if [[ "${SIGN_IDENTITY:-}" == "Developer ID Application:"* ]]; then
  notarizes=true
  : "${NOTARY_PROFILE:?is needed to notarize. Save one with: xcrun notarytool store-credentials}"
fi

# Sends a zip or DMG to Apple and waits. notarytool can end with 0 when Apple says no, so the answer is read.
notarize() {
  local answer id
  answer=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist)
  if [[ "$(plutil -extract status raw - <<< "$answer")" != "Accepted" ]]; then
    id=$(plutil -extract id raw - <<< "$answer")
    echo "Apple did not accept $1:" >&2
    xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2
    return 1
  fi
}

UNIVERSAL=1 scripts/build-app.sh
app="dist/Roly.app"
plist="$app/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$plist")
build=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$plist")
# Sparkle offers an update only when the build number goes up.
if grep -qF "<sparkle:version>$build</sparkle:version>" <<< "$(git show HEAD:appcast.xml)"; then
  echo "Build $build is out already. Raise version and build in scripts/build-app.sh first." >&2
  exit 1
fi
# With another signature than the last release, every user would lose the folder permissions.
if [[ "$(codesign -dvv "$app" 2>&1)" == *"Signature=adhoc"* ]]; then
  echo "The app is signed ad hoc. A release needs the certificate of the last one." >&2
  exit 1
fi
name="Roly-$version"
rm -f "dist/$name.zip" "dist/$name.dmg"
ditto -c -k --keepParent "$app" "dist/$name.zip"
if $notarizes; then
  notarize "dist/$name.zip"
  # The ticket goes into the app, so it opens on a Mac that is offline. The zip is made again with it.
  xcrun stapler staple -q "$app"
  rm "dist/$name.zip"
  ditto -c -k --keepParent "$app" "dist/$name.zip"
fi
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "Roly $version" -srcfolder "$stage" -format UDZO "dist/$name.dmg"
if $notarizes; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "dist/$name.dmg"
  notarize "dist/$name.dmg"
  xcrun stapler staple -q "dist/$name.dmg"
  # The same check that Gatekeeper does on the buyer's Mac.
  spctl --assess --type execute "$app"
  spctl --assess --type open --context context:primary-signature "dist/$name.dmg"
fi
(cd dist && shasum -a 256 "$name.zip" "$name.dmg" > "$name.sha256")

# Sparkle installs the zip. sign_update signs it with the private key in the login Keychain.
signature=$(.build/artifacts/sparkle/Sparkle/bin/sign_update "dist/$name.zip")
release="https://github.com/inferno332/Roly/releases"
if [[ -n "$notes" ]]; then
  description=$(cat "$notes")
else
  description="<p><a href=\"$release/tag/v$version\">See what is new in Roly $version</a></p>"
fi
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Roly</title>
    <item>
      <title>Roly $version</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$release</sparkle:fullReleaseNotesLink>
      <description><![CDATA[$description]]></description>
      <enclosure url="$release/download/v$version/$name.zip" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
echo "Packed dist/$name.zip and dist/$name.dmg, wrote appcast.xml"
cat "dist/$name.sha256"
