export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/clang
export SWIFTPM_MODULECACHE_OVERRIDE := $(CURDIR)/.build/modules
APP := dist/Headroom.app
BIN := $(if $(filter 1,$(UNIVERSAL)),.build/universal,.build/release)
UI_SOURCES := "Sources/Headroom/Updates.swift" "Sources/Headroom/Panel.swift" "Sources/Headroom/Settings.swift" \
              "Sources/Headroom/MenuController.swift" "Sources/Headroom/Mark.swift" "Sources/Headroom/Dashboard.swift"

.DEFAULT_GOAL := app

.PHONY: app test icons security
security:
	sh "Scripts/pre-commit" --all
	python3 "Tests/Security.py"

icons:
	swift "Scripts/Icon.swift"
	cp ".build/Headroom.iconset/icon_128x128.png" ".build/HeadroomBadge.png"

app: icons
ifeq ($(UNIVERSAL),1)
	swift build --force-resolved-versions -c release --arch arm64
	swift build --force-resolved-versions -c release --arch x86_64
	mkdir -p "$(BIN)"
	for name in Headroom Capture; do \
		xcrun lipo -create ".build/arm64-apple-macosx/release/$$name" ".build/x86_64-apple-macosx/release/$$name" -output "$(BIN)/$$name" || exit 1; \
	done
else
	swift build --force-resolved-versions -c release
endif
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Helpers" "$(APP)/Contents/Resources" "$(APP)/Contents/Frameworks"
	ditto ".build/release/Sparkle.framework" "$(APP)/Contents/Frameworks/Sparkle.framework"
	cp "Resources/"*.png "$(APP)/Contents/Resources/"
	cp ".build/artifacts/sparkle/Sparkle/LICENSE" "$(APP)/Contents/Resources/Sparkle-LICENSE.txt"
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

.PHONY: test-memory
test-memory: test
	swift build --force-resolved-versions -c release --target Headroom
	swiftc -O -whole-module-optimization -swift-version 6 -target "$(shell uname -m)-apple-macosx14.0" \
		-F ".build/release" -framework Sparkle -Xlinker -rpath -Xlinker "@executable_path/release" \
		-I ".build/release/Modules" ".build/release/Usage.build/"*.swift.o $(UI_SOURCES) "Tests/Memory/main.swift" -o ".build/memory"
	".build/check" --memory

.PHONY: preview
preview: icons
	swift build --force-resolved-versions --target Headroom
	cp "Resources/"*.png ".build/"
	swiftc -swift-version 6 -F ".build/debug" -framework Sparkle -Xlinker -rpath -Xlinker "@executable_path/debug" -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" -I ".build/debug/Modules" ".build/debug/Usage.build/"*.swift.o $(UI_SOURCES) "Tests/Preview/main.swift" -o ".build/preview"
	".build/preview"

.PHONY: test-menu-memory
test-menu-memory: preview
	".build/preview" --window-test --menu-memory

.PHONY: test-updates test-release
test-updates: preview
	/bin/bash "Tests/Preview/Updates.sh"

test-release:
	/bin/bash "Tests/Release.sh"

.PHONY: notarize
notarize:
	/bin/bash "Scripts/Notarize.sh"

.PHONY: appcast
appcast:
	/bin/bash "Scripts/Appcast.sh" "$(APP)"
