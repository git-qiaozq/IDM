#!/bin/bash
# 原位更新开发版。首次升级仅接管标识匹配的旧开发版，保留正式版和其他同名应用。
set -euo pipefail
src="$1"
name="IDM.app"
apps=/Applications
target="$apps/$name"
user_apps="$HOME/Applications"
user_target="$user_apps/$name"
bundle="io.github.git-qiaozq.idm"
legacy="$apps/闪电全能下载.app"
legacy_id="io.github.chenmozhe008.shandian"
lsr="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
info() { /usr/bin/plutil -extract "$2" raw -o - "$1/Contents/Info.plist"; }
[[ "$(info "$src" CFBundleIdentifier)" == "$bundle" && "$(info "$src" SDDevBuild)" == 1 ]]
[[ -x "$src/Contents/MacOS/IDM" && -x "$src/Contents/MacOS/idm-mcp" && -x "$src/Contents/Resources/gopeed" ]]

previous="$target"
if [[ -L "$target" ]]; then
  echo 'IDM 安装位置是符号链接，已停止。' >&2; exit 1
elif [[ -e "$target" ]]; then
  [[ "$(info "$target" CFBundleIdentifier)" == "$bundle" && ! "$target" -ef "$src" ]] || {
    echo "安装位置或应用标识不符，已停止。" >&2; exit 1
  }
elif [[ -d "$legacy" && ! -L "$legacy" && "$(info "$legacy" CFBundleIdentifier)" == "$legacy_id" &&
        "$(info "$legacy" SDDevBuild)" == 1 ]]; then
  previous="$legacy"
fi

mkdir -p "$user_apps"
if [[ -L "$user_target" || "$user_target" -ef "$src" || "$user_apps" -ef "$apps" ]]; then
  echo "个人应用目录中的副本位置无效，已停止：$user_target" >&2; exit 1
elif [[ -e "$user_target" ]]; then
  [[ "$(info "$user_target" CFBundleIdentifier)" == "$bundle" && "$(info "$user_target" SDDevBuild)" == 1 ]] || {
    echo "个人应用目录中已有其他应用或正式版，已保留：$user_target" >&2; exit 1
  }
fi

stage="$(mktemp -d "$apps/.idm-dev.XXXXXX")"
user_stage=""
user_placed=0
backup=""
complete=0
placed=0
finish_install() {
  if [[ "$complete" != 1 ]]; then
    if [[ "$user_placed" == 1 ]]; then
      mv "$user_target" "$user_stage/$name" || true
    fi
    if [[ -n "$user_stage" && -d "$user_stage/previous.backup" && ! -e "$user_target" ]]; then
      mv "$user_stage/previous.backup" "$user_target" || true
    fi
    # 新版已就位但注册失败时，同样恢复旧包的原始名称和位置。
    if [[ "$placed" == 1 && -d "$target" ]]; then
      "$lsr" -u "$target" >/dev/null 2>&1 || true
      mv "$target" "$stage/$name" || true
    fi
    if [[ -n "$backup" && -d "$backup" && ! -e "$previous" ]]; then
      mv "$backup" "$previous" && "$lsr" -f "$previous" || echo "旧版备份位置 $backup" >&2
    fi
  fi
  if [[ -n "$user_stage" ]]; then
    if [[ "$complete" != 1 && -d "$user_stage/previous.backup" ]]; then
      echo "个人目录的旧副本保留在 $user_stage/previous.backup" >&2
    else
      rm -rf "$user_stage"
    fi
  fi
  rm -rf "$stage"
}
trap finish_install EXIT
ditto "$src" "$stage/$name"
codesign --verify --deep --strict "$stage/$name"
# 两份都先在各自的目标目录准备并校验，通过后再退出运行中的应用。
user_stage="$(mktemp -d "$user_apps/.idm-dev.XXXXXX")"
ditto "$stage/$name" "$user_stage/$name"
codesign --verify --deep --strict "$user_stage/$name"
cmp "$stage/$name/Contents/Info.plist" "$user_stage/$name/Contents/Info.plist"
cmp "$stage/$name/Contents/MacOS/IDM" "$user_stage/$name/Contents/MacOS/IDM"

quit_if_running() {
  local process="$1" identifier="$2" i
  if pgrep -x "$process" >/dev/null; then
    osascript -e "tell application id \"$identifier\" to quit"
    for ((i=0;i<60;i++)); do
      pgrep -x "$process" >/dev/null || return 0
      sleep 0.5
    done
    echo "请保存下载任务并正常退出 $process 后重试。" >&2
    exit 1
  fi
}
if [[ "$previous" == "$legacy" ]]; then quit_if_running Shandian "$legacy_id"; fi
quit_if_running IDM "$bundle"

if [[ -d "$previous" ]]; then
  root="$HOME/Library/Application Support/IDM-Backups"
  mkdir -p "$root"
  dir="$(mktemp -d "$root/$(info "$previous" CFBundleShortVersionString)-$(date +%Y%m%d-%H%M%S)-XXXXXX")"
  backup="$dir/$(basename "$previous").backup"
  "$lsr" -u "$previous" >/dev/null 2>&1 || true
  mv "$previous" "$backup" || { "$lsr" -f "$previous" || true; exit 1; }
  echo "已保留上一版 $backup"
fi
mv "$stage/$name" "$target"
placed=1
if [[ -d "$user_target" ]]; then
  mv "$user_target" "$user_stage/previous.backup"
fi
mv "$user_stage/$name" "$user_target"
user_placed=1
"$lsr" -u "$src" >/dev/null 2>&1 || true
"$lsr" -f "$target" >/dev/null
complete=1

# Dock 里没有旧条目就不添加。只更新指向被替换的旧开发版的条目，保留位置和其余图标。
if [[ "$previous" == "$legacy" ]] && defaults read com.apple.dock persistent-apps 2>/dev/null | grep -F "$legacy_id" >/dev/null; then
  python3 "$(dirname "$0")/migrate_dock.py" "$previous" "$target" || echo "Dock 图标刷新失败，应用已安装。" >&2
elif defaults read com.apple.dock persistent-apps 2>/dev/null | grep -F "$bundle" >/dev/null; then
  killall -HUP Dock 2>/dev/null || true
fi
echo "已安装开发版 $(info "$target" CFBundleShortVersionString)  $target"
echo "已同步开发版副本 $user_target"
