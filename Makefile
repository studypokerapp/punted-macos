.PHONY: app run test release clean

app:
	xcodegen generate -q
	xcodebuild -project Punted.xcodeproj -scheme Punted -configuration Release -derivedDataPath build/dd -quiet build
	rm -rf build/Punted.app && cp -R build/dd/Build/Products/Release/Punted.app build/

run: app
	open build/Punted.app

test:
	swift test

release: app
	mkdir -p dist
	ditto -c -k --keepParent build/Punted.app dist/Punted.zip
	shasum -a 256 dist/Punted.zip

clean:
	rm -rf build dist .build Punted.xcodeproj
