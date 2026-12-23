#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source Scripts/toolchain.sh
configuration="${1:-release}"
if [[ "$configuration" == release ]]; then
    swift_options+=(-debug-info-format none)
fi
swift build "${swift_options[@]}" -c "$configuration"
binary_dir="$(swift build "${swift_options[@]}" -c "$configuration" --show-bin-path)"
bundle="$PWD/dist/Sadhane.app"
resources="$bundle/Contents/Resources"
mkdir -p "$bundle/Contents/MacOS" "$resources/kn.lproj"
cp "$binary_dir/Sadhane" "$bundle/Contents/MacOS/Sadhane"
cp Scripts/Info.plist "$bundle/Contents/Info.plist"
cp Sources/Sadhane/App.png "$resources/App.png"
cp Resources/kn.lproj/InfoPlist.strings "$resources/kn.lproj/InfoPlist.strings"
swift Scripts/pack-app-icon.swift Resources/Assets.xcassets/AppIcon.appiconset "$resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$bundle"
print -r -- "$bundle"
