#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source Scripts/toolchain.sh
test_sdk="$(xcrun --sdk macosx --show-sdk-path)"
if [[ -d "$(xcode-select -p)/SDKs/MacOSX26.sdk" ]]; then
    test_sdk="$(xcode-select -p)/SDKs/MacOSX26.sdk"
fi
architecture="$(uname -m)"
swiftc -sdk "$test_sdk" -target "${architecture}-apple-macosx26.0" -swift-version 6 \
    -module-cache-path "$PWD/.build/clang-cache" -parse-as-library -D PLANNER_TESTS \
    Sources/Sadhane/**/*.swift Tests/SadhaneTests/*.swift -o .build/planner-tests
.build/planner-tests
