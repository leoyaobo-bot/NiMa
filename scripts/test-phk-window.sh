#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
t="$(mktemp -d)"
trap 'rm -r "$t"' EXIT
python3 SDK/phk.py init "$t/example" --native-window
app="$t/Example.app"
mkdir -p "$app/Contents/MacOS"
id="$(plutil -extract id raw "$t/example/manifest.json")"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.niuma.plugin.$id</string><key>CFBundleExecutable</key><string>PluginApp</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PLIST
echo 'import AppKit; let app = NSApplication.shared; app.run()' > "$t/main.swift"
xcrun swiftc "$t/main.swift" -o "$app/Contents/MacOS/PluginApp"
codesign -s - "$app"
python3 SDK/phk.py pack "$t/example" "$t/example.phk" --app "$app" --key "$t/author.pem"
bash scripts/test-window-plugin.sh "$t/example.phk"
