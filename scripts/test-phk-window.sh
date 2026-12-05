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
cat > "$t/main.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
#if FLOATING
app.setActivationPolicy(.accessory)
let window = NSPanel(contentRect: NSRect(x: 100, y: 100, width: 640, height: 86),
                     styleMask: [.borderless], backing: .buffered, defer: false)
window.isFloatingPanel = true
window.level = .floating
window.hidesOnDeactivate = false
#else
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 820, height: 520),
                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
#endif
DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { window.makeKeyAndOrderFront(nil) }
app.run()
SWIFT
for kind in NORMAL FLOATING; do
    xcrun swiftc -D "$kind" "$t/main.swift" -o "$app/Contents/MacOS/PluginApp"
    codesign --force -s - "$app"
    package="$t/$kind.phk"
    python3 SDK/phk.py pack "$t/example" "$package" --app "$app" --key "$t/author.pem"
    NIUMA_TEST_WINDOW_KIND="$kind" bash scripts/test-window-plugin.sh "$package" --check-window
done
