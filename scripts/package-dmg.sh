#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

build="$PWD/build"
app="$build/牛马助手.app"
codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
output="$build/NiuMa-$version-macos-arm64.dmg"
stage="$(mktemp -d "$build/.niuma-dmg.XXXXXXXX")"
cleanup() {
    if [[ -e "$stage/mount/牛马助手.app" ]]; then
        hdiutil detach "$stage/mount" -quiet || return
    fi
    rm -r "$stage"
}
trap cleanup EXIT

mkdir -p "$stage/payload" "$stage/mount"
ditto "$app" "$stage/payload/牛马助手.app"
ln -s /Applications "$stage/payload/Applications"
hdiutil create -quiet -volname "NiuMa" -srcfolder "$stage/payload" -fs HFS+ -format UDZO "$stage/NiuMa.dmg"
hdiutil verify -quiet "$stage/NiuMa.dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$stage/mount" "$stage/NiuMa.dmg"
codesign --verify --deep --strict "$stage/mount/牛马助手.app"
test "$(readlink "$stage/mount/Applications")" = /Applications
hdiutil detach -quiet "$stage/mount"

mv -f "$stage/NiuMa.dmg" "$output"
printf '%s\n' "$output"
