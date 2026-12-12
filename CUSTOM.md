# Mac 定制版维护

本仓库的 `master` 跟随[官方主线](https://github.com/chenmozhe008/shandian-download/tree/master)。日常开发和安装使用 `custom`。可以直接在 GitHub 上[查看定制改动](https://github.com/git-qiaozq/IDM/compare/master...custom)，待合入的官方更新以本地检查结果为准。

## 视频代理

在「设置 → 下载 → X 和 YouTube 代理」选择连接方式。首次使用默认跟随系统。选择「自定义 HTTP 代理」后，填入代理地址并点「保存地址」，再点「测试连接」。Clash 的混合端口可以直接使用，例如 `127.0.0.1:7890`。测试用两个站点的首页检查 HTTPS 连接，单个视频仍可能有登录或地区限制。

代理按新请求生效，覆盖这两个网站的解析、下载、字幕、封面和常用媒体直链。自定义代理离线时不会自动回退到直连。「不使用显式代理」仍受系统路由和 TUN 影响。其他网站和磁力任务沿用原有策略。

## 查看与合并

在仓库根目录运行以下命令。脚本会在缺少 `upstream` 时添加官方仓库。新克隆的仓库先用 `git switch custom` 切换到定制分支。

```sh
./script/sync_upstream.py
```

默认只获取官方更新，列出还没合并的提交和本地定制文件。要看两侧的具体差异，分别执行以下命令。

```sh
git diff custom...upstream/master
git diff upstream/master...custom
```

确认要合并后，在干净的 `custom` 分支执行以下命令。

```sh
./script/sync_upstream.py --merge --push
```

脚本合并官方代码并运行测试，成功后生成保留双方历史的合并提交。它只快进 `master`，最后将两个分支一起推送到 `origin`。去掉 `--push` 可以只更新本地。本机正在使用的应用会保持原样。

## 更新本机安装

定制版会提示官方新版本，打开提示可以阅读发布说明。官方安装包会覆盖定制功能，更新定制版请从源码构建。

需要合并、安装并推送时，在同一条命令中加入 `--install` 和本次用户能感知的中英文更新说明。下面的两段文字需要按本次实际变更填写。

```sh
./script/sync_upstream.py --merge --push --install '本次中文更新说明' 'Release note in English'
```

只有安装时才递增本地开发版号并添加更新记录。脚本使用本机已安装版本、当前源码和上游版本三者中较大的版本号作为起点。合并已经完成时，也可以单独再运行一次带 `--install` 的命令。安装前会等待闪电正常退出。使用仓库自带的安装脚本时，旧应用保存在 `~/Library/Application Support/ShandianDownload-Backups/`。如需恢复，退出应用，将备份复制到「应用程序」并去掉文件名末尾的 `.backup`。

完整 Xcode 可运行所有 Swift 测试。仅有命令行工具且缺少 XCTest 时，`./script/test_custom.sh` 会明确提示并运行 Swift Testing 测试。首次在 Apple 芯片 Mac 上构建时，会在本地缓存中准备下载内核和相关工具。可用 `python3 Tests/sync_upstream_test.py` 在临时仓库演练同步。

## 遇到冲突

- 版本号不同、双方各自在日志顶部新增记录时，脚本会保留定制记录并合入官方日志。合并源码不会改变上一次安装的定制版号。
- 其他冲突会保留合并现场。用 `git status` 查看冲突文件。解决后执行 `git add <已解决的文件>` 和 `./script/test_custom.sh`，测试通过再用中文提交。要放弃本次合并，可在提交前执行 `git merge --abort`。
- 官方新增代理能力时，检查系统代理关闭、X 和 YouTube 的解析与媒体、字幕预检、封面、直链和其他网站分流。确认官方功能覆盖需求后再移除重复实现，并迁移本地偏好。合并脚本不会根据关键词自动删除定制功能。
