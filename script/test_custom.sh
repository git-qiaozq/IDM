#!/bin/bash
# 完整 Xcode 跑全部测试。只有命令行工具时使用随附的 Swift Testing。
set -euo pipefail
cd "$(dirname "$0")/.."
source script/mac_toolchain.sh
frameworks="$SHANDIAN_DEVELOPER_DIR/Library/Developer/Frameworks"
if [[ "$SHANDIAN_DEVELOPER_DIR" == */CommandLineTools && ! -d "$frameworks/XCTest.framework" ]]; then
  echo "当前命令行工具没有 XCTest，运行 Swift Testing 测试。"
  export SHANDIAN_SWIFT_TESTING_ONLY=1
  exec swift test ${SWIFT_FLAGS:-} --disable-xctest \
    -Xswiftc "-F$frameworks" -Xswiftc -plugin-path -Xswiftc "$SHANDIAN_DEVELOPER_DIR/usr/lib/swift/host/plugins/testing" \
    -Xlinker "-F$frameworks" -Xlinker -rpath -Xlinker "$frameworks" "$@"
fi
exec swift test ${SWIFT_FLAGS:-} "$@"
