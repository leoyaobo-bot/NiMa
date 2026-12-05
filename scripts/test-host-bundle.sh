#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-build/NiMa.app}"
test -x "$app/Contents/MacOS/NiuMa"
extra=$(find "$app/Contents" \( -iname '*.phk' -o -iname '*.hhplugin' -o -iname '*.dmg' -o -name '*.app' -o -name '*.appex' -o -name 'catalog.json' \) -print)
if [[ -n "$extra" ]]; then
    printf 'Unexpected tool payload in host:\n%s\n' "$extra" >&2
    exit 1
fi
codesign --verify --deep --strict "$app"
