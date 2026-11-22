#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build="${NIUMA_BUILD_DIR:-$PWD/build}"
mkdir -p "$build"
stage="$(mktemp -d "$build/.pdf-plugin.XXXXXXXX")"
trap 'rm -r "$stage"' EXIT
app="$stage/Tool.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp Plugins/PDFConversion/Info.plist "$contents/Info.plist"
cp -X Resources/{OfflineOffice,LegacyOffice}.dmg "$contents/Resources/"
cp -RX Plugins/PDFConversion/{en,zh-Hans}.lproj "$contents/Resources/"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 -module-name PDFConversionPlugin \
    Plugins/PDFConversion/{PDFPluginApp,OfflineOfficeComponent,WordPDFEngine,PDFConversionView,PDFSplit}.swift Sources/Localization.swift -o "$contents/MacOS/PluginApp"
codesign --force --sign "${NIUMA_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --deep "$app"
python3 Plugins/PDFConversion/package.py "$app" "$stage/PDFConversion.hhplugin" --build "${PDF_PLUGIN_BUILD:-2}" \
    --key "${NIUMA_PLUGIN_SIGNING_KEY:?Set NIUMA_PLUGIN_SIGNING_KEY to the publisher signing key path}" \
    --openssl "${NIUMA_OPENSSL:-openssl}"
mv "$stage/PDFConversion.hhplugin" "$build/PDFConversion.hhplugin"
printf '%s\n' "$build/PDFConversion.hhplugin"
