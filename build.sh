#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mode=${1:-build}
if [[ $# -gt 1 || ( "$mode" != build && "$mode" != validate ) ]]; then
    echo 'Usage: ./build.sh [build|validate]' >&2
    exit 2
fi

# Assemble a fresh bundle in the project. Replace only our previous build
# after every asset and both architectures have passed verification.
out=".build/$mode"
app="$out/Violet.app"
if [[ -L .build || -L "$out" || -L "$app" ]]; then
    echo "Refusing to build through a symbolic link" >&2
    exit 1
fi
mkdir -p "$out"
stage=$(mktemp -d "$out/.stage.XXXXXX")
trap 'rm -r "$stage"' EXIT
bundle="$stage/Violet.app"
mkdir -p "$bundle/Contents/"{Resources/Themes,MacOS}
plist="$bundle/Contents/Info.plist"
cp -X Resources/Info.plist "$plist"
sources=(Sources/Violet/*.swift)
flags=(-O -whole-module-optimization)
if [[ "$mode" == validate ]]; then
    sources+=(Tests/Validation.swift)
    flags+=(-D VALIDATE)
    # The test process has its own sandbox and never handles theme files.
    plutil -remove CFBundleDocumentTypes "$plist"
    plutil -remove UTExportedTypeDeclarations "$plist"
    plutil -replace CFBundleIdentifier -string com.fuyi-yang.Violet.Validation "$plist"
fi

if [[ -e "$app" ]]; then
    existing=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
    if [[ "$existing" != "$(plutil -extract CFBundleIdentifier raw "$plist")" ]]; then
        echo "Unexpected bundle identifier for $app" >&2
        exit 1
    fi
fi

minimum=$(plutil -extract LSMinimumSystemVersion raw "$plist")
for arch in arm64 x86_64; do
    swiftc "${flags[@]}" -target "$arch-apple-macos$minimum" "${sources[@]}" -o "$stage/$arch"
done
binary="$bundle/Contents/MacOS/Violet"
lipo -create "$stage/arm64" "$stage/x86_64" -output "$binary"
lipo "$binary" -verify_arch arm64 x86_64

swift Scripts/Icon.swift "$stage/Violet.iconset"
iconutil -c icns "$stage/Violet.iconset" -o "$bundle/Contents/Resources/Violet.icns"
cp -X LICENSE THIRD_PARTY_NOTICES.md "$bundle/Contents/Resources/"
for asset in Resources/Themes/{ember-coast,jade-mist}.{jpg,mp4}; do
    cp -X "$asset" "$bundle/Contents/Resources/Themes/"
done
codesign --force --sign - --entitlements Resources/Violet.entitlements "$bundle"
codesign --verify --strict --all-architectures "$bundle"
if [[ -e "$app" ]]; then
    mv "$app" "$stage/previous.app"
fi
mv "$bundle" "$app"
echo "Built $app"
if [[ "$mode" == validate ]]; then
    rm -r "$stage"
    trap - EXIT
    if [[ "${VIOLET_SNAPSHOT:-}" == 1 ]]; then
        "$app/Contents/MacOS/Violet" --snapshot
    else
        "$app/Contents/MacOS/Violet"
    fi
    exec "$app/Contents/MacOS/Violet" --restore
fi
