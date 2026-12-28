#!/usr/bin/env bash
# Explicit native build step. Not invoked by hooks.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -L "$HOME/.local/bin/claura-engine" ]]; then
    echo 'Update the desktop installation with Install.command instead.' >&2
    exit 1
fi
swift build -c release --product claura-engine
install -d "$HOME/.local/bin"
install -m 755 .build/release/claura-engine "$HOME/.local/bin/claura-engine"
# SwiftPM locates the data bundle next to the executable on macOS.
for resource in .build/release/Claura_ClauraKit.{bundle,resources}; do
    if [[ -d "$resource" ]]; then
        /usr/bin/ditto "$resource" "$HOME/.local/bin/$(basename "$resource")"
    fi
done
"$HOME/.local/bin/claura-engine" list-presets
