#!/bin/bash
# 浏览器扩展图标更新 - 重新加载助手

set -e

echo "🔄 IDM 浏览器扩展图标更新"
echo "================================"
echo ""

# Chrome 可能仍从旧路径加载。目录里的版本和浏览器上报的运行版本分别核对。
EXTENSION_PATH="$HOME/Library/Application Support/IDM/BrowserExtension"
LEGACY_PATH="$HOME/Library/Application Support/ShandianDownload/BrowserExtension"
BUNDLED_PATH="/Applications/IDM.app/Contents/Resources/BrowserExtension"
EXTENSION_ID="pggchniffhkcgigajlapkboikmgdipel"
if [ ! -f "$EXTENSION_PATH/manifest.json" ]; then
  echo "❌ 扩展目录不存在，请先运行一次 IDM 应用"
  exit 1
fi

manifest_field() { plutil -extract "$2" raw -o - "$1/manifest.json"; }
VERSION=$(manifest_field "$EXTENSION_PATH" version)
echo "IDM 扩展目录  $VERSION  $EXTENSION_PATH"
if [[ -f "$LEGACY_PATH/manifest.json" && "$(manifest_field "$LEGACY_PATH" key)" == "$(manifest_field "$EXTENSION_PATH" key)" ]]; then
  legacy_version=$(manifest_field "$LEGACY_PATH" version)
  echo "旧扩展目录    $legacy_version  $LEGACY_PATH"
  if [[ "$legacy_version" != "$VERSION" ]]; then
    echo "两个目录的版本不同。请在浏览器的 IDM 详情页查看加载来源。"
  fi
fi
if [[ -f "$BUNDLED_PATH/manifest.json" ]]; then
  bundled_version=$(manifest_field "$BUNDLED_PATH" version)
  echo "主应用内置    $bundled_version"
  if [[ "$bundled_version" != "$VERSION" ]]; then
    echo "IDM 下次启动会按内置版本更新扩展文件。"
  fi
fi
if reported=$(defaults read io.github.git-qiaozq.idm extensionLastVersion 2>/dev/null); then
  echo "浏览器上次向 IDM 报告的版本"
  echo "$reported"
fi
echo "请在扩展详情页核对实际加载的版本和路径。"
echo ""

# 检查 Chrome 是否在运行
if pgrep -x "Google Chrome" > /dev/null; then
  echo "✓ Chrome 正在运行"
  CHROME_RUNNING=1
else
  echo "○ Chrome 未运行"
  CHROME_RUNNING=0
fi

# 检查 Edge 是否在运行
if pgrep -x "Microsoft Edge" > /dev/null; then
  echo "✓ Edge 正在运行"
  EDGE_RUNNING=1
else
  echo "○ Edge 未运行"
  EDGE_RUNNING=0
fi

echo ""
echo "📋 接下来的步骤："
echo "================================"
echo ""

if [ $CHROME_RUNNING -eq 1 ]; then
  echo "Chrome 用户："
  echo "1. 在 Chrome 中打开 chrome://extensions/?id=$EXTENSION_ID"
  echo "2. 核对 IDM 的版本和加载来源"
  echo "3. 点击「重新加载」按钮（🔄）"
  echo ""
  if [[ -t 0 ]] && read -r -p "   按回车键自动打开 Chrome 扩展页面..."; then
    open -a "Google Chrome" "chrome://extensions/?id=$EXTENSION_ID"
  fi
fi

if [ $EDGE_RUNNING -eq 1 ]; then
  echo "Edge 用户："
  echo "1. 在 Edge 中打开：edge://extensions/"
  echo "2. 找到 IDM 扩展"
  echo "3. 点击「重新加载」按钮（🔄）"
  echo ""
  if [[ $CHROME_RUNNING -eq 0 && -t 0 ]] && read -r -p "   按回车键自动打开 Edge 扩展页面..."; then
    open -a "Microsoft Edge" "edge://extensions/"
  fi
fi

echo ""
echo "✨ 重新加载后测试："
echo "================================"
echo ""
echo "1. 默认状态（关闭侦测）"
echo "   → 工具栏图标应该是正常的橙色闪电，无标记"
echo ""
echo "2. 开启视频侦测"
echo "   → 点击扩展图标，打开「视频侦测」开关"
echo "   → 工具栏图标右下角应该出现绿色圆点"
echo ""
echo "3. 鼠标悬停在图标上"
echo "   → 开启时提示视频侦测已开启，关闭后恢复原图标"
echo ""
