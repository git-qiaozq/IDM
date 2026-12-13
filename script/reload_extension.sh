#!/bin/bash
# 浏览器扩展图标更新 - 重新加载助手

set -e

echo "🔄 IDM 浏览器扩展图标更新"
echo "================================"
echo ""

# 检查扩展是否已更新
EXTENSION_PATH="$HOME/Library/Application Support/IDM/BrowserExtension"
if [ ! -f "$EXTENSION_PATH/manifest.json" ]; then
  echo "❌ 扩展目录不存在，请先运行一次 IDM 应用"
  exit 1
fi

VERSION=$(grep '"version"' "$EXTENSION_PATH/manifest.json" | sed 's/.*"version": "\(.*\)".*/\1/')
echo "✓ 扩展版本：$VERSION"
echo "✓ 扩展位置：$EXTENSION_PATH"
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
  echo "1. 在 Chrome 中打开：chrome://extensions/"
  echo "2. 找到 IDM 扩展"
  echo "3. 点击「重新加载」按钮（🔄）"
  echo ""
  echo "快捷方式："
  read -p "   按回车键自动打开 Chrome 扩展页面..." -r
  open -a "Google Chrome" "chrome://extensions/"
fi

if [ $EDGE_RUNNING -eq 1 ]; then
  echo "Edge 用户："
  echo "1. 在 Edge 中打开：edge://extensions/"
  echo "2. 找到 IDM 扩展"
  echo "3. 点击「重新加载」按钮（🔄）"
  echo ""
  if [ $CHROME_RUNNING -eq 0 ]; then
    read -p "   按回车键自动打开 Edge 扩展页面..." -r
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
echo "   → 关闭时显示：IDM"
echo "   → 开启时显示：IDM：视频侦测已开启"
echo ""
echo "📄 详细报告：output/icon-modification-report.md"
echo "🎨 视觉测试：output/test-icon-logic.html"
echo ""
