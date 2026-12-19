#!/bin/zsh
# Builds a signed, notarized Halo.zip for a GitHub release, in build/release.
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Xcode → Settings → Accounts: add your Apple ID, then Manage Certificates → + →
#      "Developer ID Application". The certificate lands in your login keychain.
#   2. Make an app-specific password at account.apple.com, then store it for notarytool:
#        xcrun notarytool store-credentials halo-notary --apple-id <your Apple ID> --team-id <TEAM ID>
#
# Then:  Tools/release.sh
#   NOTARY_PROFILE=name   keychain profile from step 2 (default: halo-notary)
#   SKIP_NOTARIZE=1       sign only, for a quick local check
set -euo pipefail
cd "${0:A:h}/.."

profile="${NOTARY_PROFILE:-halo-notary}"
out=build/release
app="$out/Halo.app"
entitlements=Halo/Halo.entitlements

identity_line=$(security find-identity -v -p codesigning | grep -m1 '"Developer ID Application' || true)
if [[ -z "$identity_line" ]]; then
  echo "No Developer ID Application certificate in the keychain. See the setup steps at the top of this script." >&2
  exit 1
fi
identity=$(sed -E 's/^ *[0-9]+\) ([0-9A-F]{40}) .*/\1/' <<< "$identity_line")
version=$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' project.yml)
echo "Halo $version, signing as: $(sed -E 's/.*"(.*)"/\1/' <<< "$identity_line")"

# Build with the project's local signature, then re-sign every binary inside-out with the
# Developer ID, a secure timestamp and the hardened runtime, which notarization requires.
xcodegen generate --quiet
xcodebuild -project Halo.xcodeproj -scheme Halo -configuration Release \
  -derivedDataPath build/DerivedData -destination 'platform=macOS' -quiet clean build

rm -rf "$out"
mkdir -p "$out"
ditto build/DerivedData/Build/Products/Release/Halo.app "$app"

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
codesign --force --timestamp --options runtime --identifier "${bundle_id%.Halo}.halo-cli" \
  --sign "$identity" "$app/Contents/Helpers/halo"
codesign --force --timestamp --options runtime --entitlements "$entitlements" \
  --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"

if [[ -z "${SKIP_NOTARIZE:-}" ]]; then
  ditto -c -k --keepParent "$app" "$out/notarize.zip"
  echo "Sending to Apple for notarization. This usually takes a few minutes."
  xcrun notarytool submit "$out/notarize.zip" --keychain-profile "$profile" --wait
  rm "$out/notarize.zip"
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose=2 "$app"
fi

zip="$out/Halo-$version.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
shasum -a 256 "$zip" | tee "$zip.sha256"
echo "Ready: $(pwd)/$zip"
