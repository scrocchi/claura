#!/bin/bash
set -euo pipefail
app="$HOME/Applications/Claura.app"
bin="$HOME/.local/bin"
[[ -d "$app" && ! -L "$app" ]] || exit 0
[[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist") == org.claura.studio ]]
"$app/Contents/MacOS/claura-engine" disconnect cursor
for name in claura claura-engine; do
    if [[ -L "$bin/$name" && $(readlink "$bin/$name") == "$app/Contents/"*"/$name" ]]; then
        unlink "$bin/$name"
    fi
done
mkdir -p "$HOME/.Trash"
mv "$app" "$HOME/.Trash/Claura-$(date +%s)-$$.app"
echo 'Claura moved to Trash. Settings, sounds, backups and scenes were kept.'
