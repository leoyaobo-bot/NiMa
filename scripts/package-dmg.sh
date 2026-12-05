#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

build="${NIUMA_BUILD_DIR:-$PWD/build}"
app="$build/NiMa.app"
codesign --verify --deep --strict "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
output="$build/HappyHorse-$version-macos-arm64.dmg"
stage="$(mktemp -d "$build/.niuma-dmg.XXXXXXXX")"
cleanup() {
    if [[ -e "$stage/mount/快乐马.app" ]]; then
        hdiutil detach "$stage/mount" -quiet || return
    fi
    rm -r "$stage"
}
trap cleanup EXIT

notary_profile="${NIUMA_NOTARY_PROFILE:-}"
if [[ -n "$notary_profile" ]]; then
    [[ -n "${NIUMA_SIGN_IDENTITY:-}" && "$NIUMA_SIGN_IDENTITY" != "-" ]] || {
        echo '公证打包需要指定 Developer ID Application 签名身份。' >&2
        exit 1
    }
    codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
fi
mkdir -p "$stage/payload" "$stage/mount"
ditto "$app" "$stage/payload/快乐马.app"
if [[ -n "$notary_profile" ]]; then
    # Staple the inner app as the updater copies it out of the image.
    ditto -c -k --keepParent "$stage/payload/快乐马.app" "$stage/notarize.zip"
    xcrun notarytool submit "$stage/notarize.zip" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$stage/payload/快乐马.app"
    xcrun stapler validate "$stage/payload/快乐马.app"
fi
ln -s /Applications "$stage/payload/Applications"
hdiutil create -quiet -volname "NiMa" -srcfolder "$stage/payload" -fs HFS+ -format UDZO "$stage/NiuMa.dmg"
if [[ -n "$notary_profile" ]]; then
    codesign --sign "$NIUMA_SIGN_IDENTITY" --timestamp "$stage/NiuMa.dmg"
    xcrun notarytool submit "$stage/NiuMa.dmg" --keychain-profile "$notary_profile" --wait
    xcrun stapler staple "$stage/NiuMa.dmg"
    xcrun stapler validate "$stage/NiuMa.dmg"
fi
hdiutil verify -quiet "$stage/NiuMa.dmg"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$stage/mount" "$stage/NiuMa.dmg"
codesign --verify --deep --strict "$stage/mount/快乐马.app"
test "$(readlink "$stage/mount/Applications")" = /Applications
hdiutil detach -quiet "$stage/mount"

mv -f "$stage/NiuMa.dmg" "$output"
printf '%s\n' "$output"
