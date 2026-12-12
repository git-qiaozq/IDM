#!/bin/bash
# 未安装上游作者的辅助工具时，原位替换本机开发版。备份不用 .app 后缀，避免抢占网址关联。
set -euo pipefail
src="$1"
name="闪电全能下载.app"
target="/Applications/$name"
bundle="io.github.chenmozhe008.shandian"
lsr="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
info() { /usr/bin/plutil -extract "$2" raw -o - "$1/Contents/Info.plist"; }

[[ "$(info "$src" CFBundleIdentifier)" == "$bundle" && "$(info "$src" SDDevBuild)" == 1 ]]
[[ -x "$src/Contents/MacOS/Shandian" && -x "$src/Contents/Resources/gopeed" ]]
if [[ -e "$target" ]]; then
  [[ ! -L "$target" && "$(info "$target" CFBundleIdentifier)" == "$bundle" && ! "$target" -ef "$src" ]] || {
    echo "安装位置或应用标识不符，已停止。" >&2; exit 1
  }
fi
stage="$(mktemp -d /Applications/.shandian-dev.XXXXXX)"
backup=""
finish_install() {
  if [[ -n "$backup" && -d "$backup" && ! -e "$target" ]]; then
    mv "$backup" "$target" && "$lsr" -f "$target" || echo "旧版保存在 $backup" >&2
  fi
  rm -rf "$stage"
}
trap finish_install EXIT
ditto "$src" "$stage/$name"
codesign --verify --deep --strict "$stage/$name"

if pgrep -x Shandian >/dev/null; then
  osascript -e 'tell application id "io.github.chenmozhe008.shandian" to quit'
  for ((i=0;i<60;i++)); do
    pgrep -x Shandian >/dev/null || break
    sleep 0.5
  done
  if pgrep -x Shandian >/dev/null; then
    echo "闪电仍在运行，请保存任务并退出后重试。" >&2
    exit 1
  fi
fi
if [[ -d "$target" ]]; then
  root="$HOME/Library/Application Support/ShandianDownload-Backups"
  mkdir -p "$root"
  dir="$(mktemp -d "$root/$(info "$target" CFBundleShortVersionString)-$(date +%Y%m%d-%H%M%S)-XXXXXX")"
  backup="$dir/$name.backup"
  "$lsr" -u "$target" >/dev/null 2>&1 || true
  mv "$target" "$backup"
  echo "已保留上一版 $backup"
fi
mv "$stage/$name" "$target"
"$lsr" -u "$src" >/dev/null 2>&1 || true
"$lsr" -f "$target" >/dev/null
if defaults read com.apple.dock persistent-apps 2>/dev/null | grep -F "$bundle" >/dev/null; then
  killall -HUP Dock 2>/dev/null || true
fi
echo "已安装开发版 $(info "$target" CFBundleShortVersionString)  $target"
