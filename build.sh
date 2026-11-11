#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist
stage="$(mktemp -d dist/.niuma.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
app="$stage/NiuMa.app"
extension="$app/Contents/PlugIns/NiumaFinder.appex"
mkdir -p "$app/Contents/MacOS" "$extension/Contents/MacOS"
target="$(uname -m)-apple-macos14.0"
swiftc -target "$target" -module-cache-path "${TMPDIR:-/tmp}/niuma-swift-cache" -Osize -module-name NiuMa Sources/Registry.swift Sources/Client.swift -o "$app/Contents/MacOS/NiuMa"
clang -target "$target" -c Sources/ExtensionMain.c -o "$stage/ExtensionMain.o"
swiftc -target "$target" -module-cache-path "${TMPDIR:-/tmp}/niuma-swift-cache" -Osize -parse-as-library -module-name NiumaFinder Sources/Registry.swift Sources/Finder.swift "$stage/ExtensionMain.o" -framework Foundation -framework FinderSync -o "$extension/Contents/MacOS/NiumaFinder"
mkdir -p "$stage/NiuMa.iconset" "$app/Contents/Resources"
swift -module-cache-path "${TMPDIR:-/tmp}/niuma-swift-cache" Scripts/MakeIcons.swift     "$stage/NiuMa.iconset" "$app/Contents/Resources/MenuCow.png"
python3 - "$stage/NiuMa.iconset" "$app/Contents/Resources/NiuMa.icns" <<'PYICNS'
from pathlib import Path
import struct
import sys

iconset, output = map(Path, sys.argv[1:])
images = [
    (b"icp4", "icon_16x16.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for kind, filename in images:
    png = (iconset / filename).read_bytes()
    chunks.extend(struct.pack(">4sI", kind, len(png) + 8) + png)
output.write_bytes(struct.pack(">4sI", b"icns", len(chunks) + 8) + chunks)
PYICNS
cp Resources/App.plist "$app/Contents/Info.plist"
cp Resources/Finder.plist "$extension/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" "$extension/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$extension"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$stage/NiuMa.zip"
unzip -tq "$stage/NiuMa.zip"
rm -rf dist/NiuMa.app
mv "$app" "$stage/NiuMa.zip" dist/
