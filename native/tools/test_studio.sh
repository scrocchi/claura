#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
testdir=$(mktemp -d /private/tmp/claura-web.XXXXXX)
trap 'rm -rf "$testdir"' EXIT
export CLAURA_DATA="$testdir/data" CLAURA_SOCKET_DIR="$testdir/isolated"
ditto -x -k Dist/Claura-0.7.0-macOS-arm64.zip "$testdir"
HOME="$testdir" "$testdir/Claura/Install.command"
cli="$testdir/.local/bin/claura"
"$cli" mute >/dev/null
"$cli" emit start first
"$cli" emit writing second
b=.build/release
swiftc -parse-as-library -I "$b/Modules" -Xcc "-fmodule-map-file=$b/ClauraWire.build/module.modulemap" \
    "$b"/{ClauraClient,ClauraTransport,ClauraWire}.build/*.o tools/test_studio.swift -o "$testdir/probe"
"$testdir/probe" "$testdir"
"$cli" stop
