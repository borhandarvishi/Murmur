#!/bin/bash
# Builds the app and packs it into build/Murmur-<version>.dmg.
# With a Developer ID, set MURMUR_IDENTITY to sign for distribution; notarize the result with notarytool.
set -euo pipefail
cd "$(dirname "$0")/.."

Scripts/build.sh
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R build/Murmur.app "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Murmur -srcfolder "$stage" -format UDZO "build/Murmur-$version.dmg"
echo "$PWD/build/Murmur-$version.dmg"
