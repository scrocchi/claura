#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=0.7.0
if [[ ${1:-} != --skip-build ]]; then swift build -c release; fi
out="$PWD/Dist"
mkdir -p "$out"
work=$(mktemp -d /private/tmp/claura-package.XXXXXX)
trap 'rm -rf "$work"' EXIT
root="$work/Claura"
app="$root/Claura.app"
res="$app/Contents/Resources"
mac="$app/Contents/MacOS"
mkdir -p "$res" "$mac" "$work/Claura.iconset"
swiftc -parse-as-library tools/icon.swift -o "$work/icon"
"$work/icon" "$work/Claura.iconset"
iconutil -c icns "$work/Claura.iconset" -o "$res/Claura.icns"
install -m 755 .build/release/{Claura,claura-engine} "$mac/"
install -m 755 bin/claura "$res/"
cp LICENSE "$res/"
cp -R Studio Sources/ClauraKit/Presets Sources/ClauraKit/Ambiences "$res/"
cp Distribution/* "$root/"
cp LICENSE HOW_TO_INSTALL.md INSTALL_FOR_AGENTS.md "$root/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Claura</string>
<key>CFBundleExecutable</key><string>Claura</string>
<key>CFBundleIconFile</key><string>Claura.icns</string>
<key>CFBundleIdentifier</key><string>org.claura.studio</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>fr</string><string>de</string><string>ar</string><string>ko</string><string>ja</string><string>zh-Hans</string><string>zh-Hant</string></array>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
sign=(--force --sign "${CLAURA_SIGN_IDENTITY:--}")
if [[ -n ${CLAURA_SIGN_IDENTITY:-} ]]; then sign+=(--options runtime --timestamp); fi
codesign "${sign[@]}" "$mac/claura-engine"
codesign "${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
archs=$(lipo -archs "$mac/claura-engine" | tr ' ' '-')
name="Claura-$version-macOS-$archs.zip"
ditto -c -k --keepParent --norsrc "$root" "$out/$name"
(cd "$out"; shasum -a 256 "$name" | tee "$name.sha256")
