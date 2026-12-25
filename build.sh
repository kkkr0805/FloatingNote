#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=".build/浮动便签.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/modules .build/Note.iconset
flags=(-swift-version 5 -module-cache-path "$PWD/.build/modules")
swiftc "${flags[@]}" Tools/Icon.swift -o .build/icon
.build/icon
iconutil -c icns .build/Note.iconset -o "$app/Contents/Resources/Note.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
for arch in arm64 x86_64; do
    swiftc "${flags[@]}" -O -whole-module-optimization -target "$arch-apple-macos14.0" Shared/*.swift Sources/*.swift -o ".build/FloatingNote-$arch"
    swiftc "${flags[@]}" -O -whole-module-optimization -target "$arch-apple-macos14.0" Shared/*.swift CLI/*.swift -o ".build/helper-$arch"
done
lipo -create .build/helper-arm64 .build/helper-x86_64 -output "$app/Contents/MacOS/floating-note"
codesign --force --sign - --identifier io.github.kkkr0805.FloatingNote.cli "$app/Contents/MacOS/floating-note"
lipo -create .build/FloatingNote-arm64 .build/FloatingNote-x86_64 -output "$app/Contents/MacOS/FloatingNote"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent --norsrc "$app" .build/FloatingNote-macOS.zip
