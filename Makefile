.PHONY: app run test update-key release clean

app:
	xcodegen generate -q
	xcodebuild -project Punted.xcodeproj -scheme Punted -configuration Release -derivedDataPath build/dd -quiet build
	rm -rf build/Punted.app && cp -R build/dd/Build/Products/Release/Punted.app build/

# Quits a copy that is already running, or `open` would only bring the old one forward.
run: app
	-pkill -x Punted && sleep 1
	open build/Punted.app

test:
	swift test

# Once: makes the key that signs updates. The private half stays in your login keychain.
update-key:
	./scripts/update-key.sh

# make release VERSION=0.2.0
release:
	./scripts/release.sh $(VERSION)

clean:
	rm -rf build dist .build Punted.xcodeproj
