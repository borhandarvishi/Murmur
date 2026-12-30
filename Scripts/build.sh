#!/bin/bash
# Builds build/Murmur.app. Needs Scripts/setup.sh once before; Xcode is optional.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f Vendor/tinyasr/target/release/libtinyasr.a ] || { echo "Run Scripts/setup.sh first." >&2; exit 1; }

swift build -c release --product Murmur

# Everything but the system must be inside the app, or it won't open on another Mac.
if otool -L .build/release/Murmur | tail -n +2 | grep -vE '^\s+(/usr/lib|/System)/'; then
  echo "The app depends on the files above, which other Macs don't have." >&2
  exit 1
fi

app=build/Murmur.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Models"
cp .build/release/Murmur "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/Fonts Resources/Murmur.icns "$app/Contents/Resources/"
# Only these ship; every other language is downloaded from inside the app.
cp Models/{en-ru-uk.tzf,silero_vad.onnx,tinypar.tpar,tinylid.bin} "$app/Contents/Resources/Models/"
cp LICENSE THIRD_PARTY.md "$app/Contents/Resources/"
# The hardened runtime is what notarization asks for; the entitlement lets the microphone through it.
codesign --force --options runtime --entitlements Resources/Murmur.entitlements --sign "${MURMUR_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
