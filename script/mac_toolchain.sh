# 供开发版打包和测试共用。命令行工具的 macOS 27 SDK 缺少 SwiftUI 宏，优先用同机的 26 SDK。
SHANDIAN_DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"
if [[ "$SHANDIAN_DEVELOPER_DIR" == */CommandLineTools && -d "$SHANDIAN_DEVELOPER_DIR/SDKs/MacOSX26.sdk" &&
      -z "${SWIFT_FLAGS:-}" && ! -e "$SHANDIAN_DEVELOPER_DIR/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
  SWIFT_FLAGS="--build-system native --sdk $SHANDIAN_DEVELOPER_DIR/SDKs/MacOSX26.sdk"
fi
