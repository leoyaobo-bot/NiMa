#!/bin/bash
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 || ( $# -eq 2 && "$2" != "--check-window" ) ]]; then
    echo "Usage: $0 package.hhplugin [--check-window]" >&2
    exit 2
fi
package="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
shift
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
xcrun swiftc -swift-version 5 Sources/{Localization,PluginWorker,WindowPlugin,WebPlugin,PluginStore,PluginMarket,PluginManager,PluginPermissionPrompt}.swift Tests/WindowPluginTests.swift -o "$work/check"
"$work/check" "$package" "$work/Plugins" "$@" > "$work/result"
echo 'Verified signed window plugin in a temporary installation.'
