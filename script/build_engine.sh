#!/bin/bash
# 编译打过补丁的 Gopeed 内核（闪电全能下载用）。补丁：engine/shandian-gopeed-v1.9.3.patch
#   - BT 块完成记录落盘 + 不用 .part 文件：重启内核不再整片重新校验
#   - 全局下载限速（BT 和直链共用，配置 extra.shandianDownloadLimit，KB/s）
#   - PUT /api/v1/tasks/{id}/stream：边下边播（按播放顺序下）
# 工具链与源码在本地缓存中，网络代理沿用当前终端环境。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
B="${SHANDIAN_ENGINE_DIR:-$ROOT/tmp/native-engine}"
mkdir -p "$B"
GO_VERSION="go1.27.5"
GO_SHA256="fc3e42ad253316ca380b8c79650e5949a2070035240bcba14020400eef19d2b0"
if [ ! -x "$B/go/bin/go" ] || [ "$("$B/go/bin/go" env GOVERSION 2>/dev/null || true)" != "$GO_VERSION" ]; then
  [ -d "$B/go" ] && mv "$B/go" ~/.Trash/"go-old-$(date +%s)"
  curl -fsSL --retry 2 -o "$B/go.tgz" "https://go.dev/dl/${GO_VERSION}.darwin-arm64.tar.gz"
  echo "${GO_SHA256}  $B/go.tgz" | shasum -a 256 -c -
  tar xzf "$B/go.tgz" -C "$B" && mv "$B/go.tgz" ~/.Trash/
fi
PATCH="$ROOT/engine/shandian-gopeed-v1.9.3.patch"
if [[ ! -d "$B/gopeed-src/.git" ]] || ! git -C "$B/gopeed-src" apply --reverse --check "$PATCH" 2>/dev/null; then
  src="$(mktemp -d "$B/gopeed-src.XXXXXX")"
  git clone -q --depth 1 --branch v1.9.3 https://github.com/GopeedLab/gopeed.git "$src"
  git -C "$src" apply "$PATCH"
  if [[ -e "$B/gopeed-src" ]]; then mv "$B/gopeed-src" "$src.previous"; fi
  mv "$src" "$B/gopeed-src"
fi
mkdir -p "$B/gopeed-src/cmd/web/dist" && echo '<!doctype html><title>Shandian engine</title>' > "$B/gopeed-src/cmd/web/dist/index.html"
cd "$B/gopeed-src"
# 必须开 CGO：不开时 anacrolix 用纯 Go 的 uTP（anacrolix/utp），连 uTP 用户很差，10-28 实测只剩 1 个连接、几十 KB/s；
# 使用 xcode-select 选中的工具链，兼容独立命令行工具。
X="${DEVELOPER_DIR:-$(xcode-select -p)}"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
for A in ${SHANDIAN_ENGINE_ARCHS:-arm64 amd64}; do
  CA=$([ $A = amd64 ] && echo x86_64 || echo arm64)
  DEVELOPER_DIR="$X" SDKROOT="$SDK" CC="clang -arch $CA" CXX="clang++ -arch $CA" \
    PATH="$X/Toolchains/XcodeDefault.xctoolchain/usr/bin:$B/go/bin:$PATH" GOPATH="$B/gopath" GOMODCACHE="$B/gopath/pkg/mod" \
    GOCACHE="$B/gocache" GOTOOLCHAIN=local GOFLAGS=-mod=mod CGO_ENABLED=1 GOOS=darwin GOARCH=$A \
    go build -tags web -trimpath -ldflags "-s -w" -o "$B/gopeed-shandian-$A" ./cmd/web
  "$B/go/bin/go" version -m "$B/gopeed-shandian-$A" | grep 'go-libutp' >/dev/null || { echo "$A 没编进 libutp，检查 CGO"; exit 1; }
  lipo -info "$B/gopeed-shandian-$A"
done
