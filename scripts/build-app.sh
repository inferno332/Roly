#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds dist/Roly.app, signed for local use.
# SIGN_IDENTITY="Developer ID Application: Name (TEAM)" signs it for other people's Macs instead.
# UNIVERSAL=1 builds for Apple silicon and Intel. It takes twice as long, so only package.sh sets it.
set -euo pipefail
cd "$(dirname "$0")/.."
# Raise both for each release. Sparkle compares the build number.
version="0.6.0"
build="8"
strings="$PWD/.build/strings"
mkdir -p "$strings"
swift build -c release -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$strings"
python3 scripts/check-strings.py "$strings"
app="dist/Roly.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bin="$(swift build -c release --show-bin-path)"
# A new file, not the old one written over: a Roly that runs from here would crash.
rm -f "$app/Contents/MacOS/Roly"
if [[ -n "${UNIVERSAL:-}" ]]; then
  # One build per processor, joined here. Everything else in the app is the same for both.
  binaries=()
  for arch in arm64 x86_64; do
    swift build -c release --arch "$arch" --product Roly
    binaries+=("$(swift build -c release --arch "$arch" --show-bin-path)/Roly")
  done
  lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/Roly"
  # The names of all functions are more than half of the file, and only a crash report needs them. A copy keeps them:
  # atos -o dist/Roly-<version>-names -arch arm64 -l <where Roly was loaded> <address in the report>
  cp "$app/Contents/MacOS/Roly" "$(dirname "$app")/Roly-$version-names"
  strip -STx "$app/Contents/MacOS/Roly"
else
  cp "$bin/Roly" "$app/Contents/MacOS/Roly"
fi
rm -rf "$app/Contents/Resources/Roly_RolyArt.bundle"
ditto "$bin/Roly_RolyArt.bundle" "$app/Contents/Resources/Roly_RolyArt.bundle"
# Sparkle updates the app itself. The binary looks for it in Contents/Frameworks.
mkdir -p "$app/Contents/Frameworks"
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Roly"
cp LICENSE NOTICE.md Resources/AppIcon.icns "$app/Contents/Resources/"
xcrun xcstringstool compile --output-directory "$app/Contents/Resources" Localization/Localizable.xcstrings
# What macOS shows when it asks whether Roly may read a folder. It wants the text in Info.plist too, see below.
xcrun xcstringstool compile --output-directory "$app/Contents/Resources" Localization/InfoPlist.xcstrings
# The names in the Services menu of Finder. The keys are the names under NSServices below.
xcrun xcstringstool compile --output-directory "$app/Contents/Resources" Localization/ServicesMenu.xcstrings
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>vi</string></array>
<key>CFBundleExecutable</key><string>Roly</string>
<key>CFBundleIdentifier</key><string>dev.local.roly</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Roly</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>App or folder</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>com.apple.application-bundle</string><string>public.folder</string></array>
</dict></array>
<key>NSServices</key><array><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Uninstall with Roly</string></dict>
<key>NSMessage</key><string>uninstallWithRoly</string>
<key>NSPortName</key><string>Roly</string>
<key>NSRequiredContext</key><dict/>
<key>NSSendFileTypes</key><array><string>com.apple.application-bundle</string></array>
</dict><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Show in Roly Disk Usage</string></dict>
<key>NSMessage</key><string>showInRolyDiskUsage</string>
<key>NSPortName</key><string>Roly</string>
<key>NSRequiredContext</key><dict/>
<key>NSSendFileTypes</key><array><string>public.folder</string><string>public.volume</string></array>
</dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>SUFeedURL</key><string>https://raw.githubusercontent.com/inferno332/Roly/main/appcast.xml</string>
<key>SUPublicEDKey</key><string>ItSWHaXi9ohSrBiRJVK/mC6ADYRNI9lykON5tY9xoSg=</string>
</dict></plist>
P
/usr/libexec/PlistBuddy -c "Merge $app/Contents/Resources/en.lproj/InfoPlist.strings" "$app/Contents/Info.plist"
# macOS ties folder permissions to the signature. An ad-hoc signature changes with every build,
# so macOS asks again each time. A fixed local certificate keeps the permissions.
identity="${SIGN_IDENTITY:-Roly Dev}"
if ! security find-identity -p codesigning | grep -qF "\"$identity\""; then
  if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    echo "No certificate \"$identity\" in the Keychain." >&2
    exit 1
  fi
  echo "No certificate \"$identity\": signing ad hoc, macOS will ask for permissions again."
  identity="-"
fi
# Apple notarizes only apps with the hardened runtime and a timestamp. Other certificates have no team,
# and the hardened runtime then refuses to load Sparkle.
sign=(codesign --force --sign "$identity")
if [[ "$identity" == "Developer ID Application:"* ]]; then sign+=(--options runtime --timestamp); fi
# Sparkle's helpers are signed inside out, before the framework and the app.
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for part in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app ""; do
  "${sign[@]}" --preserve-metadata=entitlements "$sparkle/$part"
done
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
