#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
app="$PWD/GPU Watch.app"
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
swift Scripts/icon.swift "$app/Contents/Resources/GPUWatch.icns"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos14.0" Sources/*.swift -o ".build/GPUWatch-$arch"
done
lipo -create .build/GPUWatch-arm64 .build/GPUWatch-x86_64 -output "$app/Contents/MacOS/GPUWatch"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent --norsrc "$app" .build/GPU-Watch-macOS.zip
echo "$app"
