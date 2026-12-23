# Sourced by the build and test scripts after they enter the repository.
mkdir -p "$PWD/.build/clang-cache"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
swift_options=(--manifest-cache none --cache-path "$PWD/.build/cache")
developer_dir="$(xcode-select -p)"
if [[ "$developer_dir" == */CommandLineTools && -d "$developer_dir/SDKs/MacOSX26.sdk" ]]; then
    swift_options+=(--sdk "$developer_dir/SDKs/MacOSX26.sdk")
fi
if [[ "${SADHANE_NESTED_SANDBOX:-0}" == 1 ]]; then
    swift_options+=(--disable-sandbox)
fi
