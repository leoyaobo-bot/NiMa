#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d)"
trap 'rm -r "$stage"' EXIT
for name in Focus Idle Denied; do
    python3 SDK/phk.py init "$stage/$name" --native-switch
done
cp docs/plugins/examples/focus-switch/main.swift "$stage/Focus/main.swift"
# The same code, packaged without the power capability, must fail in the runner.
cp docs/plugins/examples/focus-switch/main.swift "$stage/Denied/main.swift"
python3 - "$stage/Focus/manifest.json" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["permissions"] = ["power.assertions"]
path.write_text(json.dumps(manifest))
PY
# Probe a synthetic, normally readable file outside the worker's staging directory.
printf 'fixture' > "$stage/private-fixture"
python3 - "$stage" <<'FIXTURE'
import json, sys
from pathlib import Path
stage = Path(sys.argv[1])
source = stage / "Idle/main.swift"
probe = "if open(" + json.dumps(str(stage / "private-fixture")) + ", O_RDONLY) >= 0 { exit(2) }"
source.write_text(source.read_text().replace("import Darwin", "import Darwin\n" + probe))
FIXTURE
# A cold worker may need several seconds before it has acquired the assertion.
python3 - "$stage/Focus/main.swift" <<'FIXTURE'
from pathlib import Path
import sys
source = Path(sys.argv[1])
source.write_text(source.read_text().replace("var assertion =", "sleep(2)\nvar assertion ="))
FIXTURE
for name in Focus Idle Denied; do
    python3 SDK/phk.py pack "$stage/$name" "$stage/$name.phk" --key "$stage/private/test.pem"
done
xcrun swiftc -swift-version 5 Sources/{Localization,PluginWorker,WindowPlugin,WebPlugin,PluginStore,PluginMarket,PluginManager,PluginPermissionPrompt}.swift Tests/NativePHKTests.swift -o "$stage/verify"
"$stage/verify" "$stage"
