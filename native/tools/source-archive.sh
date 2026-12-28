#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/Dist"
mkdir -p "$out"
dir=$(mktemp -d /private/tmp/claura-source.XXXXXX)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/Claura"
for item in Package.swift LICENSE README.md HOW_TO_INSTALL.md INSTALL_FOR_AGENTS.md CHANGELOG.md .claude-plugin .gitignore Sources Tests Studio Distribution bin commands docs hooks tools; do
    /usr/bin/rsync -a --exclude '__pycache__' --exclude '.DS_Store' --exclude 'claura-engine' "$item" "$dir/Claura/"
done
name=Claura-0.7.0-source.zip
ditto -c -k --keepParent --norsrc "$dir/Claura" "$out/$name"
(cd "$out"; shasum -a 256 "$name" | tee "$name.sha256")
