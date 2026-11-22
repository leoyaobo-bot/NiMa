#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != arm64 ]]; then
    echo '快乐马当前需要 Apple 芯片 Mac。' >&2
    exit 1
fi

build="${NIUMA_BUILD_DIR:-$PWD/build}"
app="$build/快乐马.app"
mkdir -p "$build"
stage="$(mktemp -d "$build/.niuma-build.XXXXXXXX")"
staged_app="$stage/快乐马.app"
previous="$stage/previous.app"
cleanup() {
    if [[ -d "$previous" && ! -e "$app" ]]; then
        mv "$previous" "$app" || return
    fi
    rm -r "$stage"
}
trap cleanup EXIT

mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp Config/NiuMa.plist "$staged_app/Contents/Info.plist"
cp -X Resources/{HorseApp.icns,HorseMenu.pdf} "$staged_app/Contents/Resources/"
cp -RX Resources/{en,zh-Hans}.lproj "$staged_app/Contents/Resources/"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 -module-name NiuMa \
    Sources/{NiuMaApp,PluginAuthor,PluginMarket,PluginManager,PluginStore,PluginWorker,WindowPlugin,Localization}.swift -o "$staged_app/Contents/MacOS/NiuMa"
# Use the same certificate across builds when a signing identity is available.
codesign --force --sign "${NIUMA_SIGN_IDENTITY:--}" "$staged_app"
codesign --verify --deep --strict "$staged_app"
if [[ -e "$app" ]]; then
    mv "$app" "$previous"
fi
mv "$staged_app" "$app"
cp Examples/KeepAwake/KeepAwake.hhplugin "$build/KeepAwake.hhplugin"
printf '%s\n' "$app"
