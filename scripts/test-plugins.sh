#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/happyhorse-plugin-tests.XXXXXXXX")"
trap 'rm -r "$work"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$work/modules" \
    Sources/{Localization,PluginWorker,WindowPlugin,WebPlugin,PluginStore,PluginMarket,PluginManager,PluginPermissionPrompt}.swift Tests/PluginWorkflowTests.swift -o "$work/tests"
"$work/tests" Tests/Fixtures/KeepAwake-v1.hhplugin "${1:-Tests/Fixtures/KeepAwake-v3.hhplugin}" "${2:-Tests/Fixtures/KeepAwake-v4.hhplugin}"
