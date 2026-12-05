#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != arm64 ]]; then
    echo 'NiMa 当前需要 Apple 芯片 Mac。' >&2
    exit 1
fi

build="${NIUMA_BUILD_DIR:-$PWD/build}"
app="$build/NiMa.app"
mkdir -p "$build"
stage="$(mktemp -d "$build/.niuma-build.XXXXXXXX")"
staged_app="$stage/NiMa.app"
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
case "${NIUMA_UPDATE_CHANNEL:-stable}" in
    stable|test) /usr/bin/plutil -insert ClientUpdateChannel -string "${NIUMA_UPDATE_CHANNEL:-stable}" "$staged_app/Contents/Info.plist" ;;
    *) echo "NIUMA_UPDATE_CHANNEL must be stable or test." >&2; exit 1 ;;
esac
cp -X Resources/{HorseApp.icns,HorseMenu.pdf} "$staged_app/Contents/Resources/"
cp -RX Resources/{en,zh-Hans}.lproj "$staged_app/Contents/Resources/"
xcrun swiftc -module-cache-path "$stage/modules" -O -swift-version 5 -target arm64-apple-macosx15.0 -module-name NiuMa \
    Sources/{NiuMaApp,HappyHorseSettings,ClientRelease,ClientInstaller,ClientUpdater,PluginAuthor,PluginPermissionPrompt,PluginMarket,PluginManager,WebPlugin,PluginStore,PluginWorker,WindowPlugin,Localization}.swift -o "$staged_app/Contents/MacOS/NiuMa"
# Use the same certificate across builds when a signing identity is available.
identity="${NIUMA_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
    codesign --force --sign - "$staged_app"
else
    codesign --force --sign "$identity" --options runtime --timestamp "$staged_app"
fi
codesign --verify --deep --strict "$staged_app"
if [[ -e "$app" ]]; then
    mv "$app" "$previous"
fi
mv "$staged_app" "$app"
printf '%s\n' "$app"
