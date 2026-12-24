.PHONY: build run test palette-test bar-test overlay-test validate tools
build:
	./build.sh build

run: build
	open .build/build/Violet.app

test: palette-test bar-test overlay-test

.PHONY: simulate
simulate: test
	VIOLET_SIMULATE=1 ./build.sh validate

validate: test
	./build.sh validate

THEME := Sources/Violet/Theme.swift Sources/Violet/BarPalette.swift
ART := $(THEME) $(addprefix Sources/Violet/,Celestial.swift MenuBarAccent.swift Starlight.swift ThemeArt.swift WaterDragon.swift)

.build:
	mkdir -p .build

palette-test: .build/palette-tests
	$< Resources/Themes/ember-coast.mp4
	$< Resources/Themes/jade-mist.mp4

.build/palette-tests: Sources/Violet/BarPalette.swift Tests/PaletteTests.swift | .build
	swiftc -O $^ -o $@

bar-test: .build/bar-render
	$<

.build/bar-render: $(ART) Tests/BarRenderTests.swift | .build
	swiftc -O $^ -o $@

overlay-test: .build/overlay-tests
	$<

.build/overlay-tests: $(THEME) Tests/OverlayTests.swift | .build
	swiftc -O $^ -o $@

tools: | .build
	swiftc -O Tests/Meter.swift -o .build/meter
	swiftc -O Tests/Cover.swift -o .build/cover

.PHONY: theme-tool preview-theme animate-still
theme-tool: .build/theme-tool
.build/theme-tool: Scripts/ThemeTool.swift $(THEME) Sources/Violet/Movie.swift | .build
	swiftc -O -parse-as-library $^ -o $@

preview-theme: .build/preview-theme
.build/preview-theme: Scripts/PreviewTheme.swift $(ART) Sources/Violet/Movie.swift Sources/Violet/StatusMark.swift | .build
	swiftc -O -parse-as-library $^ -o $@

animate-still: .build/animate-still
.build/animate-still: Scripts/AnimateStill.swift | .build
	swiftc -O -parse-as-library $^ -o $@
