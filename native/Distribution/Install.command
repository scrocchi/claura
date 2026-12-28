#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
src="$PWD/Claura.app"
apps="$HOME/Applications"
app="$apps/Claura.app"
bin="$HOME/.local/bin"
backup="$HOME/Library/Application Support/Claura/Backups/$(date +%Y%m%d-%H%M%S)-$$"
id() { /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist"; }
[[ $(id "$src") == org.claura.studio ]]
/usr/bin/codesign --verify --strict --deep "$src"
if [[ -L "$app" || ( -e "$app" && $(id "$app") != org.claura.studio ) ]]; then
    echo "Another application already occupies $app" >&2; exit 1
fi
for tool in claura claura-engine; do
    file="$bin/$tool"
    if [[ -L "$file" ]]; then
        [[ $(readlink "$file") == "$app/Contents/"*"/$tool" ]] || { echo "Existing link: $file" >&2; exit 1; }
    elif [[ -e "$file" ]]; then
        if [[ "$tool" != claura-engine || ! -f "$file" || ! -d "$bin/Claura_ClauraKit.bundle" ]]; then
            echo "Existing command: $file" >&2; exit 1
        fi
    fi
done
mkdir -p "$apps" "$bin"
stage=$(mktemp -d "$apps/.claura.XXXXXX")
/usr/bin/ditto "$src" "$stage/Claura.app"
/usr/bin/codesign --verify --strict --deep "$stage/Claura.app"
if [[ -d "$app" ]]; then
    mkdir -p "$backup"
    mv "$app" "$backup/Claura.app"
fi
if ! mv "$stage/Claura.app" "$app"; then
    if [[ -d "$backup/Claura.app" ]]; then mv "$backup/Claura.app" "$app"; fi
    exit 1
fi
rmdir "$stage"
if [[ -f "$bin/claura-engine" && ! -L "$bin/claura-engine" ]]; then
    mkdir -p "$backup"
    mv "$bin/claura-engine" "$backup/"
fi
ln -sfn "$app/Contents/Resources/claura" "$bin/claura"
ln -sfn "$app/Contents/MacOS/claura-engine" "$bin/claura-engine"
echo 'Claura installed. Open Claura in Applications or run ~/.local/bin/claura'
if [[ -d "$backup" ]]; then echo "Previous version saved in $backup"; fi
