#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

developer_dir=$(xcode-select -p)
testing_plugins="$developer_dir/usr/lib/swift/host/plugins/testing"
if [ -f "$testing_plugins/libTestingMacros.dylib" ]; then
    # The standalone Command Line Tools put the test macros in a separate directory.
    exec swift test --disable-xctest -Xswiftc -plugin-path -Xswiftc "$testing_plugins" "$@"
fi
exec swift test "$@"
