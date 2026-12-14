#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

build_args=(-c release --arch arm64 --arch x86_64)
swift build "${build_args[@]}"
bin_path="$(swift build "${build_args[@]}" --show-bin-path)"

app="build/KOSend.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_path/KOSend" "$app/Contents/MacOS/KOSend"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R Resources/en.lproj Resources/fr.lproj "$app/Contents/Resources/"

if [[ -n "${VERSION:-}" ]]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
    plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$app/Contents/Info.plist"
fi

codesign --force --sign - "$app"

echo "$(pwd)/$app"
