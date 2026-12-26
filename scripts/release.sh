#!/bin/bash
# Builds, signs, notarises and zips a release, and writes the update list. Publishes nothing.
#
#   ./scripts/release.sh 0.2.0
#
# Needs: a "Developer ID Application" certificate, `make update-key` done once, and a notary login:
#   xcrun notarytool store-credentials punted --apple-id <you@example.com> --team-id <TEAMID>
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "release: $*" >&2; exit 1; }
setting() { sed -n "s/^ *$1: *\"\{0,1\}\([^\"]*\)\"\{0,1\} *$/\1/p" project.yml | head -1; }

version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "give a version such as 0.2.0"
repo=$(setting PUNTED_REPO)
[[ -n $(setting SPARKLE_PUBLIC_KEY) ]] || fail "no update key yet: run 'make update-key'"
team=$(security find-identity -v -p codesigning | sed -n 's/.*"Developer ID Application: .*(\([A-Z0-9]*\))".*/\1/p' | head -1)
[[ -n $team ]] || fail "no 'Developer ID Application' certificate: Xcode > Settings > Accounts > Manage Certificates"
profile=${NOTARY_PROFILE:-punted}
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || fail "no notary login named '$profile' (see the top of this script)"
[[ -z $(git status --porcelain) ]] || fail "commit your changes first, so the release matches the source"

swift test
xcodegen generate -q
work=build/release
out=dist/$version
rm -rf "$work" "$out"
mkdir -p "$work" "$out"

xcodebuild archive -project Punted.xcodeproj -scheme Punted -configuration Release -quiet \
  -derivedDataPath build/dd-release -archivePath "$work/Punted.xcarchive" \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$version" PUNTED_UPDATES=YES \
  CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$team" \
  ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS=--timestamp

cat > "$work/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$team</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$work/Punted.xcarchive" -exportPath "$work/export" \
  -exportOptionsPlist "$work/export.plist" -quiet
app=$work/export/Punted.app

echo "Sending to Apple to be notarised..."
ditto -c -k --keepParent "$app" "$work/notarise.zip"
result=$(xcrun notarytool submit "$work/notarise.zip" --keychain-profile "$profile" --wait)
echo "$result"
grep -q "status: Accepted" <<<"$result" || fail "Apple rejected it: xcrun notarytool log <id> --keychain-profile $profile"
xcrun stapler staple "$app"
spctl --assess --type execute "$app"

ditto -c -k --keepParent "$app" "$out/Punted-$version.zip"
build/dd-release/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast \
  --download-url-prefix "https://github.com/$repo/releases/download/v$version/" "$out"

echo
echo "Ready in $out. To publish:"
echo "  gh release create v$version $out/Punted-$version.zip $out/appcast.xml --repo $repo --title $version --generate-notes"
