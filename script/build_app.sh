#!/usr/bin/env bash
# build_app.sh [run|package] —— 编译、打包成 dist/IDM.app（run 时顺便打开）
# ARCH=arm64|x86_64 指定芯片（默认本机）；本机以外的芯片只打包到 dist/<芯片>/，不会打开
set -euo pipefail
APP_NAME="IDM"; EXECUTABLE_NAME="IDM"; BUNDLE_ID="io.github.git-qiaozq.idm"; APP_VERSION="0.23.18"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
ARCH="${ARCH:-$(uname -m)}"
case "$ARCH" in arm64) GOARCH=arm64 ;; x86_64) GOARCH=amd64 ;; *) echo "ARCH 只能是 arm64 或 x86_64"; exit 1 ;; esac
ENGINE_BIN="${IDM_ENGINE_BIN:-${IDM_ENGINE_DIR:-$ROOT/tmp/native-engine}/gopeed-idm-$GOARCH}"
if [[ "$ARCH" == "$(uname -m)" ]]; then APP="$ROOT/dist/$APP_NAME.app"; else APP="$ROOT/dist/$ARCH/$APP_NAME.app"; fi
APP="${IDM_BUILD_APP_PATH:-${SHANDIAN_BUILD_APP_PATH:-$APP}}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:-Apple Development}"
security find-identity -v -p codesigning 2>/dev/null | grep -q "$CODESIGN_IDENTITY" || CODESIGN_IDENTITY="-"

# 默认生成开发版；正式包必须明确指定，并从版本标签对应的干净源码构建。
check_changelog() {
  local file="$1" suffix="$2" heading
  heading="$(awk '/^## / { print; exit }' "$file")"
  case "$heading" in
    "## $APP_VERSION · "????-??-??"$suffix") ;;
    *) echo "$file 首节应为 ${APP_VERSION}，并使用对应的版本标记。" >&2; return 1 ;;
  esac
  if ! awk '/^## / { if (++sections == 2) exit } sections == 1 && /^- [^[:space:]]/ { notes++ } END { exit !notes }' "$file"; then
    echo "$file 的 $APP_VERSION 小节缺少更新内容。" >&2
    return 1
  fi
}

DEV_BUILD=1
if [[ "${IDM_RELEASE_BUILD:-${SHANDIAN_RELEASE_BUILD:-0}}" == "1" ]]; then
  if [[ -n "$(git status --porcelain 2>/dev/null)" ]] || ! git rev-parse -q --verify "refs/tags/v${APP_VERSION}^{commit}" >/dev/null || [[ "$(git rev-parse HEAD)" != "$(git rev-parse "refs/tags/v${APP_VERSION}^{commit}")" ]]; then
    echo "正式打包需要干净的工作区，以及指向当前提交的 v${APP_VERSION} 标签。" >&2
    exit 1
  fi
  if grep -q '^## .*（开发版）$' "$ROOT/CHANGELOG.md" "$ROOT/CHANGELOG.en.md"; then
    echo "CHANGELOG 还有开发版小节：发版前要把它们汇总进正式版这一节。" >&2
    exit 1
  fi
  check_changelog CHANGELOG.md ""
  check_changelog CHANGELOG.en.md ""
  DEV_BUILD=0
elif [[ "${1:-}" == "--install-dev" ]]; then
  if git rev-parse -q --verify "refs/tags/v${APP_VERSION}^{commit}" >/dev/null; then
    echo "v${APP_VERSION} 已有正式版标签，请递增开发版版本号。" >&2
    exit 1
  fi
  check_changelog CHANGELOG.md "（开发版）"
fi

CHECK="$ROOT/script/components.py"
COMPONENT_ARGS=(--binary "$ENGINE_BIN" --arch "$GOARCH")
if [[ "$DEV_BUILD" == 0 ]]; then
  : "${IDM_COMPONENT_REVIEW:?正式包需先生成并人工核准组件检查报告}"
  COMPONENT_ARGS+=(--release --review "$IDM_COMPONENT_REVIEW")
fi
# 旧版无凭据时从锁定源码重建。手动指定的内核始终严格核验，绝不覆盖。
if [[ -z "${IDM_ENGINE_BIN:-}" && ( ! -x "$ENGINE_BIN" || ! -f "$ENGINE_BIN.build.json" ||
      script/build_engine.sh -nt "$ENGINE_BIN" || engine/shandian-gopeed-v1.9.3.patch -nt "$ENGINE_BIN" ) ]]; then
  IDM_ENGINE_ARCHS="$GOARCH" ./script/build_engine.sh
fi
[[ -x "$ENGINE_BIN" ]] || { echo "找不到可执行的下载内核：$ENGINE_BIN" >&2; exit 1; }
python3 "$CHECK" check "${COMPONENT_ARGS[@]}"

TRIPLE="$ARCH-apple-macosx14.0"
# 有外层沙箱（如编辑器内置终端）时 sandbox-exec 无法嵌套，可传 SWIFT_FLAGS=--disable-sandbox
source script/mac_toolchain.sh
SWIFT_FLAGS="${SWIFT_FLAGS:-}"
swift build -c release --triple "$TRIPLE" $SWIFT_FLAGS
BIN="$(swift build -c release --triple "$TRIPLE" --show-bin-path $SWIFT_FLAGS)/$EXECUTABLE_NAME"

# 图标：AppIcon-source.png 更新过才重做 icns
ICNS="$ROOT/Resources/AppIcon.icns"
if [[ ! -f "$ICNS" || "$ROOT/Resources/AppIcon-source.png" -nt "$ICNS" ]]; then
  SET="$ROOT/tmp/AppIcon.iconset"; rm -rf "$SET"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ROOT/Resources/AppIcon-source.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$ROOT/Resources/AppIcon-source.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$ICNS"; rm -rf "$SET"
fi

# 固定官方目录版：首次打包下载并校验，安装包自带，运行时仍可后台更新。
YTDLP_VERSION=$(python3 "$CHECK" read yt-dlp.version)
YTDLP_SHA256=$(python3 "$CHECK" read yt-dlp.zipSHA256)
YTDLP_CACHE="$ROOT/tmp/yt-dlp-$YTDLP_VERSION"
YTDLP_ZIP="$YTDLP_CACHE/yt-dlp_macos.zip"
mkdir -p "$YTDLP_CACHE"
if [[ ! -f "$YTDLP_ZIP" ]] || ! printf '%s  %s\n' "$YTDLP_SHA256" "$YTDLP_ZIP" | shasum -a 256 -c >/dev/null 2>&1; then
  curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 2 -o "$YTDLP_ZIP" "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp_macos.zip"
fi
printf '%s  %s\n' "$YTDLP_SHA256" "$YTDLP_ZIP" | shasum -a 256 -c >/dev/null

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXECUTABLE_NAME"
cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/CHANGELOG.md" "$ROOT/CHANGELOG.en.md" "$APP/Contents/Resources/"  # 「关于 → 更新记录」直接读它，英文界面读 .en
cp "$ROOT/Resources/done.wav" "$APP/Contents/Resources/done.wav"  # 下载完成提示音（script/make_done_sound.py 生成）
cp -R "$ROOT/browser-extension" "$APP/Contents/Resources/BrowserExtension"  # 启动时拷到 Application Support（浏览器认固定路径）
ditto -x -k "$YTDLP_ZIP" "$APP/Contents/Resources/yt-dlp_macos"
test -x "$APP/Contents/Resources/yt-dlp_macos/yt-dlp_macos"
printf '%s\n' "$YTDLP_VERSION" > "$APP/Contents/Resources/yt-dlp-version.txt"
# 打过补丁的内核（script/build_engine.sh 编出来的）；App 启动时发现和本机装的不一样就换上
cp "$ENGINE_BIN" "$APP/Contents/Resources/gopeed"
cp -R "$ROOT/Resources/en.lproj" "$APP/Contents/Resources/en.lproj"
# 中文表由英文表的键生成（键 = 值）：中文包要是空的，系统会退回开发语言英文，界面就中英混排
ZH_LPROJ="$APP/Contents/Resources/zh-Hans.lproj"; mkdir -p "$ZH_LPROJ"
sed -E 's/^("([^"\\]|\\.)*")[[:space:]]*=.*;$/\1 = \1;/' "$ROOT/Resources/en.lproj/Localizable.strings" > "$ZH_LPROJ/Localizable.strings"
plutil -lint -s "$ZH_LPROJ/Localizable.strings"
printf '"CFBundleName" = "%s";\n"CFBundleDisplayName" = "%s";\n' "$APP_NAME" "$APP_NAME" > "$ZH_LPROJ/InfoPlist.strings"
# 隐私授权框里的说明（中文）；不写这段系统只给一句干巴巴的「想访问下载文件夹中的文件」
cat >> "$ZH_LPROJ/InfoPlist.strings" <<'STRINGS'
"NSDownloadsFolderUsageDescription" = "IDM 要读「下载」里的任务文件夹，才能显示交给迅雷的那些任务的进度。";
"NSDesktopFolderUsageDescription" = "只有当你把下载保存到「桌面」时，IDM 才会用到这个文件夹。";
"NSDocumentsFolderUsageDescription" = "只有当你把下载保存到「文稿」时，IDM 才会用到这个文件夹。";
"NSRemovableVolumesUsageDescription" = "只有当你把下载目录设在移动硬盘上时，IDM 才会读到它。";
"NSNetworkVolumesUsageDescription" = "只有当你把下载目录设在网络磁盘上时，IDM 才会读到它。";
STRINGS
# 强调色（琥珀）：侧栏选中行、按钮等系统控件跟随它；SwiftPM 不编译 xcassets，这里用 actool 单独编
# actool 必须写一份 partial Info.plist，但下面的 Info.plist 是手写的、用不到它：写到系统临时目录，用完删掉
if xcrun --find actool >/dev/null 2>&1; then
  ASSETS_PLIST="$(mktemp -t idm-assets).plist"
  xcrun actool "$ROOT/Resources/Assets.xcassets" --compile "$APP/Contents/Resources" --platform macosx \
    --minimum-deployment-target 14.0 --accent-color AccentColor --output-partial-info-plist "$ASSETS_PLIST" >/dev/null
  rm -f "$ASSETS_PLIST" "${ASSETS_PLIST%.plist}"
elif [[ "$DEV_BUILD" == 1 ]]; then
  # 首次从旧版升级时，还没有同名的 IDM.app。
  for installed in "/Applications/$APP_NAME.app" "/Applications/闪电全能下载.app"; do
    if [[ -f "$installed/Contents/Resources/Assets.car" ]]; then
      echo "开发版沿用已安装应用的强调色资源。"
      cp "$installed/Contents/Resources/Assets.car" "$APP/Contents/Resources/"
      break
    fi
  done
  [[ -f "$APP/Contents/Resources/Assets.car" ]] || echo "开发版使用系统强调色。"
elif [[ "$(git rev-parse HEAD:Resources/Assets.xcassets)" == "9a53eebf22303e2bc94bc4dfaa80165d15c34e1f" ]]; then
  # 仅命令行工具环境。目录树与编译时一致才使用随源码保存的两套 macOS 14 强调色。
  printf '%s  %s\n' d0806b529edda43ba0d7f982ee6557f3453ce8210f5ad68d72e68e31aa89eec0 Resources/Precompiled/Assets.car | shasum -a 256 -c -
  cp "$ROOT/Resources/Precompiled/Assets.car" "$APP/Contents/Resources/"
else
  echo "颜色资源已变更，需要使用 Xcode 重新编译。" >&2; exit 1
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
  <key>CFBundleExecutable</key><string>$EXECUTABLE_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>NSAccentColorName</key><string>AccentColor</string>
  <key>CFBundleShortVersionString</key><string>$APP_VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>SDDevBuild</key><string>$DEV_BUILD</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSDownloadsFolderUsageDescription</key><string>IDM reads tasks inside your Downloads folder to show the progress of downloads it handed to Thunder.</string>
  <key>NSDesktopFolderUsageDescription</key><string>IDM only touches the Desktop for downloads you choose to save there.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>IDM only touches Documents for downloads you choose to save there.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>IDM only touches external drives that hold download folders you picked.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>IDM only touches network volumes that hold download folders you picked.</string>
  <key>CFBundleURLTypes</key><array>
    <dict><key>CFBundleURLName</key><string>磁力链接</string><key>CFBundleURLSchemes</key><array><string>magnet</string></array></dict>
    <dict><key>CFBundleURLName</key><string>ed2k 链接</string><key>CFBundleURLSchemes</key><array><string>ed2k</string></array></dict>
    <dict><key>CFBundleURLName</key><string>IDM</string><key>CFBundleURLSchemes</key><array><string>idm</string><string>shandian</string></array></dict>
  </array>
  <key>CFBundleDocumentTypes</key><array>
    <dict><key>CFBundleTypeName</key><string>BitTorrent 种子</string><key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>org.bittorrent.torrent</string></array>
      <key>CFBundleTypeExtensions</key><array><string>torrent</string></array></dict>
  </array>
</dict></plist>
PLIST
# 在签名改写二进制之前，核对内核副本与组件版本，写入随包清单。
python3 "$CHECK" bundle "${COMPONENT_ARGS[@]}" --resources "$APP/Contents/Resources"
# 给 AI 工具用的 MCP 服务，先于 App 本身签名
cp "$(dirname "$BIN")/IDMMCP" "$APP/Contents/MacOS/idm-mcp"
if [[ "$DEV_BUILD" == 0 ]]; then
  # 公开包不携带本机调试路径。只处理打包副本，在签名前完成。
  xcrun strip -S "$APP/Contents/MacOS/$EXECUTABLE_NAME" "$APP/Contents/MacOS/idm-mcp"
fi
codesign --force --sign "$CODESIGN_IDENTITY" --identifier "$BUNDLE_ID.mcp" --timestamp=none "$APP/Contents/MacOS/idm-mcp"
# 内核和 yt-dlp 原来是 ad-hoc 签名（identifier 是 a.out）：系统隐私授权把这种程序当「没身份的陌生人」，
# 换成同一张证书签，身份跟着 App 走，读「下载」的授权才可能沿用（11-15 老弹授权框的诱因之一）
codesign --force --sign "$CODESIGN_IDENTITY" --identifier "$BUNDLE_ID.engine" --timestamp=none "$APP/Contents/Resources/gopeed"
codesign --force --sign "$CODESIGN_IDENTITY" --identifier "$BUNDLE_ID.ytdlp" --timestamp=none "$APP/Contents/Resources/yt-dlp_macos/yt-dlp_macos"
# 没有 Apple 开发者身份时，本机安装版单独固定钥匙串组件，不改变发布包签名。
if [[ "${1:-}" == "--install-dev" && "$DEV_BUILD" == 1 && "$ARCH" == "$(uname -m)" &&
      ( "$CODESIGN_IDENTITY" == "-" || -f "$HOME/Library/Application Support/IDM-Development/identity" ) ]]; then
  local_identity="$(python3 "$ROOT/script/dev_signing.py" "$APP")"
  codesign --force --sign "$local_identity" --keychain "$HOME/Library/Keychains/login.keychain-db" \
    --identifier "$BUNDLE_ID" --options runtime --timestamp=none "$APP"
else
  codesign --force --sign "$CODESIGN_IDENTITY" --identifier "$BUNDLE_ID" --timestamp=none "$APP"
fi
codesign --verify --strict "$APP"
echo "打包完成：$APP"
lipo -info "$APP/Contents/MacOS/$EXECUTABLE_NAME" "$APP/Contents/Resources/gopeed"

# 收尾：只留当前这版的产物，其余移进废纸篓（11-15 用户定：每发一版留几百兆受不了）。
# 移之前必须先注销 LaunchServices —— 废纸篓里的同名 App 会和已装的抢同一个 bundle id，
# 「交给迅雷」时可能启动到旧包，辅助功能授权也就永远对不上（11-15 踩过这个坑）。
cleanup_previous_outputs() {
  local trash="$HOME/.Trash"
  local lsr="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  local cur; cur="$(cd "$(dirname "$APP")" && pwd)"
  local base rel keep d app name
  for base in "$ROOT/output/dev" "$ROOT/output/release"; do
    [[ -d "$base" ]] || continue
    if [[ "$cur" == "$base"/* ]]; then
      rel="${cur#"$base"/}"
      keep="$base/${rel%%/*}"   # 同一个版本目录整体保留（正式包有 AppleSilicon / Intel 两个子目录）
    else
      keep="$(ls -1dt "$base"/*/ 2>/dev/null | head -1 || true)"
      keep="${keep%/}"
    fi
    for d in "$base"/*; do
      [[ -d "$d" ]] || continue
      [[ "$d" == "$keep" ]] && continue
      for app in "$d"/*.app "$d"/*/*.app; do
        [[ -e "$app" ]] && { "$lsr" -u "$app" >/dev/null 2>&1 || true; }
      done
      name="IDM 构建-$(basename "$base")-$(basename "$d")-$(date +%Y%m%d%H%M%S)"
      mv "$d" "$trash/$name" 2>/dev/null && echo "已把上一版产物移入废纸篓：${d#"$ROOT"/}"
    done
  done
  # 用自定义路径构建时 dist 会一直是旧的，一并清掉
  if [[ "$cur" != "$ROOT/dist"* && -d "$ROOT/dist" ]]; then
    while IFS= read -r app; do "$lsr" -u "$app" >/dev/null 2>&1 || true; done \
      < <(find "$ROOT/dist" -maxdepth 3 -name "*.app" -type d 2>/dev/null)
    mv "$ROOT/dist" "$trash/IDM 构建-dist-$(date +%Y%m%d%H%M%S)" 2>/dev/null && echo "已把旧 dist 移入废纸篓"
  fi
}
cleanup_previous_outputs
if [[ "${1:-run}" == "--install-dev" ]]; then
  [[ "$DEV_BUILD" == 1 && "$ARCH" == "$(uname -m)" ]] || { echo '只能安装本机架构的开发构建。' >&2; exit 1; }
  "$ROOT/script/install_dev_local.sh" "$APP"
fi
if [[ "${1:-run}" == "run" && "$ARCH" == "$(uname -m)" ]]; then open "$APP"; fi
