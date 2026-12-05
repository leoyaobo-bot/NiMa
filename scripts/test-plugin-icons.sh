#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -r "$stage"' EXIT
# Allow the same acceptance test to run against a freshly downloaded author skill.
packer="${1:-SDK/phk.py}"
reviewer="${2:-SDK/review.py}"
python3 "$packer" init "$stage/web"
python3 "$packer" init "$stage/switch" --native-switch
python3 "$packer" init "$stage/window" --native-window

python3 - "$stage" <<'PY'
import struct, sys, zlib
from pathlib import Path
root = Path(sys.argv[1])
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
def png(rgba):
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 32,32,8,6,0,0,0)) +
            chunk(b"IDAT", zlib.compress((b"\0"+bytes(rgba)*32)*32)) + chunk(b"IEND", b""))
(root/'icon.png').write_bytes(png([244,50,21,255]))
(root/'second.png').write_bytes(png([29,190,120,255]))
PY
app="$stage/App.app"
mkdir -p "$app/Contents/MacOS"
id="$(plutil -extract id raw "$stage/window/manifest.json")"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.niuma.plugin.$id</string><key>CFBundleExecutable</key><string>PluginApp</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PLIST
echo 'import AppKit; NSApplication.shared.run()' > "$stage/window.swift"
xcrun swiftc "$stage/window.swift" -o "$app/Contents/MacOS/PluginApp"
codesign --force --sign - "$app"

for kind in web switch window; do
    cp "$stage/icon.png" "$stage/$kind/icon.png"
    extra=()
    if [[ "$kind" == window ]]; then extra=(--app "$app"); fi
    python3 "$packer" pack "$stage/$kind" "$stage/$kind.phk" --key "$stage/author.pem" ${extra[@]+"${extra[@]}"}
done

mkdir "$stage/market"
# Use a separate disposable signing identity for the catalog.
python3 "$packer" pack "$stage/web" "$stage/bootstrap.phk" --key "$stage/market.pem"
id="$(plutil -extract id raw "$stage/web/manifest.json")"
for version in web updated removed; do
    if [[ "$version" == updated ]]; then cp "$stage/second.png" "$stage/web/icon.png"; fi
    if [[ "$version" == removed ]]; then rm "$stage/web/icon.png"; fi
    if [[ "$version" != web ]]; then
        python3 - "$stage/web/manifest.json" <<'PY'
import json, sys
from pathlib import Path
p=Path(sys.argv[1])
m=json.loads(p.read_text()); m["build"]+=1; p.write_text(json.dumps(m))
PY
        python3 "$packer" pack "$stage/web" "$stage/$version.phk" --key "$stage/author.pem"
    fi
    python3 "$reviewer" "$stage/$version.phk" "$stage/market" --key "$stage/market.pem"
    if [[ "$version" == removed ]]; then test ! -e "$stage/market/$id/icon.png"
    else cmp "$stage/web/icon.png" "$stage/market/$id/icon.png"; fi
    python3 - "$stage/market/catalog.json" "$version" <<'PY'
import base64, json, sys
with open(sys.argv[1]) as f: entry=json.loads(base64.b64decode(json.load(f)["catalog"]))["entries"][0]
assert entry["minimumHostBuild"] == (20 if sys.argv[2]=="removed" else 23)
PY
done
printf 'invalid' > "$stage/web/icon.png"
if python3 "$packer" pack "$stage/web" "$stage/invalid.phk" --key "$stage/author.pem"; then exit 1; fi
xcrun swiftc -swift-version 5 Sources/{Localization,PluginWorker,WindowPlugin,WebPlugin,PluginStore,PluginMarket,PluginManager,PluginPermissionPrompt}.swift Tests/PluginIconTests.swift -o "$stage/check"
"$stage/check" "$stage"
