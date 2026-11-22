#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if (( $# % 2 != 0 )); then
    echo "Usage: $0 [source expected-pages]..." >&2
    exit 2
fi
build="${NIUMA_BUILD_DIR:-$PWD/build}"
work="$(mktemp -d "${TMPDIR:-/tmp}/niuma-pdf-tests.XXXXXXXX")"
trap 'rm -r "$work"' EXIT
xcrun swiftc -swift-version 5 Sources/{Localization,PluginStore,WindowPlugin,PluginMarket,PluginManager,PluginWorker}.swift Tests/WindowPluginTests.swift -o "$work/install"
app="$("$work/install" "$build/PDFConversion.hhplugin" "$work/Plugins")"
codesign --verify --strict --deep "$app"
cat > "$work/fixture.rtf" <<'RTF'
{\rtf1\ansi\deff0
{\fonttbl{\f0 Helvetica;}}
\f0\fs28 NiuMa PDF export sample\par
\fs22 First page\par
\page
Second page\par
}
RTF
textutil -convert docx -output "$work/fixture.docx" "$work/fixture.rtf"
printf '中文合同测试甲乙丙丁\n授权书，仿宋测试\n' > "$work/chinese.txt"
textutil -convert docx -font 'Songti SC' -output "$work/chinese.docx" "$work/chinese.txt"

# Resolve the converter with Bundle.main just as the app does.
harness="$work/Test.app/Contents"
mkdir -p "$harness/MacOS" "$harness/Resources"
cp "$app/Contents/Info.plist" "$harness/Info.plist"
ln -s "$app/Contents/Resources/OfflineOffice.dmg" "$harness/Resources/OfflineOffice.dmg"
ln -s "$app/Contents/Resources/LegacyOffice.dmg" "$harness/Resources/LegacyOffice.dmg"
cp -R "$app"/Contents/Resources/{en,zh-Hans}.lproj "$harness/Resources/"
xcrun swiftc -swift-version 5 Plugins/PDFConversion/{OfflineOfficeComponent,WordPDFEngine,PDFSplit}.swift Sources/Localization.swift Tests/PDFWorkflowTests.swift -o "$harness/MacOS/NiuMa"
"$harness/MacOS/NiuMa" --check-localization en -AppleLanguages '(en-US)'
"$harness/MacOS/NiuMa" --check-localization zh-Hans -AppleLanguages '(zh-CN)'
# The production converter denies networking after mounting its bundled image.
/usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' "$harness/MacOS/NiuMa" "$work/fixture.docx" "$@"
