export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/clang
export SWIFTPM_MODULECACHE_OVERRIDE := $(CURDIR)/.build/modules
APP := dist/Headroom.app
BIN := .build/release

.DEFAULT_GOAL := app

.PHONY: app test icons security
security:
	sh "Scripts/pre-commit" --all
	python3 "Tests/Security.py"

icons:
	swift "Scripts/Icon.swift"
	cp ".build/Headroom.iconset/icon_128x128.png" ".build/HeadroomBadge.png"

app: icons
	swift build --force-resolved-versions -c release
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Helpers" "$(APP)/Contents/Resources" "$(APP)/Contents/Frameworks"
	ditto "$(BIN)/Sparkle.framework" "$(APP)/Contents/Frameworks/Sparkle.framework"
	cp "Resources/"*.png "$(APP)/Contents/Resources/"
	cp "Info.plist" "$(APP)/Contents/Info.plist"
	/bin/bash "Scripts/ConfigureUpdates.sh" "$(APP)"
	xcrun strip -S -o "$(APP)/Contents/MacOS/Headroom" "$(BIN)/Headroom"
	xcrun strip -S -o "$(APP)/Contents/Helpers/Capture" "$(BIN)/Capture"
	cp ".build/HeadroomBadge.png" "$(APP)/Contents/Resources/"
	iconutil -c icns ".build/Headroom.iconset" -o "$(APP)/Contents/Resources/Headroom.icns"
	codesign --force --sign - "$(APP)/Contents/Helpers/Capture"
	codesign --force --sign - "$(APP)"
	codesign --verify --deep --strict "$(APP)"

test:
	swift build --force-resolved-versions --product Capture
	swiftc "Sources/Usage/"*.swift "Tests/UsageTests/main.swift" -o ".build/check"
	".build/check"

.PHONY: preview
preview: icons
	swift build --force-resolved-versions --target Headroom
	cp "Resources/"*.png ".build/"
	swiftc -swift-version 6 -F ".build/debug" -framework Sparkle -Xlinker -rpath -Xlinker "@executable_path/debug" -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" -I ".build/debug/Modules" ".build/debug/Usage.build/"*.swift.o "Sources/Headroom/Updates.swift" "Sources/Headroom/Panel.swift" "Sources/Headroom/Settings.swift" "Sources/Headroom/MenuController.swift" "Sources/Headroom/Mark.swift" "Sources/Headroom/Dashboard.swift" "Tests/Preview/main.swift" -o ".build/preview"
	".build/preview"

.PHONY: test-updates
test-updates: preview
	/bin/bash "Tests/Preview/Updates.sh"

.PHONY: notarize
notarize:
	/bin/bash "Scripts/Notarize.sh"

.PHONY: appcast
appcast:
	/bin/bash "Scripts/Appcast.sh" "$(APP)"
