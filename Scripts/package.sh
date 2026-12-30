#!/bin/bash
# Builds the app and packs it into build/Murmur.dmg. The name has no version, so the readme can link to the latest one.
# With a Developer ID, set MURMUR_IDENTITY to sign for distribution; notarize the result with notarytool.
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build.sh
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R build/Murmur.app "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Murmur -srcfolder "$stage" -format UDZO build/Murmur.dmg
hdiutil verify -quiet build/Murmur.dmg
shasum -a 256 build/Murmur.dmg
