#!/bin/bash
# Makes (or reads) the key that signs updates, and puts its public half in project.yml.
# The private half stays in your login keychain. Back it up: without it you cannot ship updates.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate -q
xcodebuild -project Punted.xcodeproj -scheme Punted -derivedDataPath build/dd -resolvePackageDependencies -quiet
bin=build/dd/SourcePackages/artifacts/sparkle/Sparkle/bin

"$bin/generate_keys"
key=$("$bin/generate_keys" -p)
sed -i '' "s|^\( *SPARKLE_PUBLIC_KEY: \).*|\1\"$key\"|" project.yml
echo "Public key written to project.yml. Commit that change."
