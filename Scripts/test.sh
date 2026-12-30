#!/bin/bash
# Runs the tests. Without Xcode, Swift Testing sits where the compiler doesn't look by itself.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=()
clt=/Library/Developer/CommandLineTools/Library/Developer
if [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ]; then
  flags=(-Xswiftc -F"$clt/Frameworks" -Xlinker -F"$clt/Frameworks"
         -Xlinker -rpath -Xlinker "$clt/Frameworks" -Xlinker -rpath -Xlinker "$clt/usr/lib")
fi
exec swift test --disable-xctest "${flags[@]}" "$@"
