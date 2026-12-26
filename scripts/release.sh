#!/bin/bash
# Builds, signs, notarises and zips a release, and writes the update list. Publishes nothing.
#
#   ./scripts/release.sh 0.2.0
#
# Needs: the Apple Developer account signed in to Xcode, and `make update-key` done once.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "release: $*" >&2; exit 1; }
setting() { sed -n "s/^ *$1: *\"\{0,1\}\([^\"]*\)\"\{0,1\} *$/\1/p" project.yml | head -1; }

version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "give a version such as 0.2.0"
repo=$(setting PUNTED_REPO)
[[ -n $(setting SPARKLE_PUBLIC_KEY) ]] || fail "no update key yet: run 'make update-key'"
# Xcode signs and notarises with the Apple ID signed in under Settings > Accounts (its Developer ID certificate may live at Apple,
# not in this keychain), so no certificate file or notary password is needed here.
team=${PUNTED_TEAM:-$(setting PUNTED_TEAM)}
[[ -n $team ]] || fail "set PUNTED_TEAM (your Apple Developer team id) in project.yml"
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
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$team" \
  ENABLE_HARDENED_RUNTIME=YES -allowProvisioningUpdates

cat > "$work/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$team</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
echo "Sending to Apple to be notarised..."
xcodebuild -exportArchive -archivePath "$work/Punted.xcarchive" -exportPath "$work/upload" \
  -exportOptionsPlist "$work/export.plist" -allowProvisioningUpdates -quiet

# the notarised app, with its ticket stapled, is ready a few minutes later
for try in $(seq 1 60); do
  xcodebuild -exportNotarizedApp -archivePath "$work/Punted.xcarchive" -exportPath "$work/export" >"$work/notary.log" 2>&1 && break
  [[ $try == 60 ]] && { cat "$work/notary.log" >&2; fail "not notarised after 30 minutes: see Xcode > Window > Organizer"; }
  sleep 30
done
app=$work/export/Punted.app
xcrun stapler validate "$app"
spctl --assess --type execute "$app"

ditto -c -k --keepParent "$app" "$out/Punted-$version.zip"
build/dd-release/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast \
  --download-url-prefix "https://github.com/$repo/releases/download/v$version/" "$out"

echo
echo "Ready in $out. To publish:"
echo "  gh release create v$version $out/Punted-$version.zip $out/appcast.xml --repo $repo --title $version --generate-notes"
