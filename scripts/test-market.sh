#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/happyhorse-market.XXXXXXXX")"
trap 'rm -r "$tmp"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$tmp/modules" \
    Sources/{Localization,WindowPlugin,WebPlugin,PluginStore,PluginMarket,PluginManager,PluginPermissionPrompt,PluginWorker}.swift \
    Tests/PluginMarketTests.swift -o "$tmp/tests"
"$tmp/tests" "${1:-build/plugin-runtime}" Tests/Fixtures/KeepAwake-v1.hhplugin "${@:2}"
