# IDM macOS 版维护

`main` 是独立维护的默认分支，日常开发和安装都使用它。`upstream` 分支跟随[官方主线](https://github.com/chenmozhe008/shandian-download/tree/master)，仅用于同步和比较。可以在 GitHub 上[查看主线的定制改动](https://github.com/git-qiaozq/IDM/compare/upstream...main)。

## 从闪电全能下载升级

1. 保存下载任务并退出旧应用。运行 `./script/build_app.sh --install-dev` 时，安装脚本会核对新旧应用标识并验证新包签名，并将匹配的旧开发版备份到 `~/Library/Application Support/IDM-Backups/`。保留原有正式版和其他同名应用。首次启动时请避免同时运行两个版本，它们使用相同的本机端口。
2. 打开 `/Applications/IDM.app`。首次启动时，IDM 从 `~/Library/Application Support/ShandianDownload/` 复制任务库、配置和登录信息到同级的 `IDM/` 目录，导入偏好设置，保留旧记录。旧内核还在关闭、数据被占用或配置损坏时，先处理提示再重试。系统若重新询问文件夹或辅助功能权限，请按需授权。
3. 在「设置 → 高级设置」确认代理和自定义视频网站名单。检查下载历史、默认打开方式、登录启动项和需要登录的网站。扩展的标识不变，浏览器仍从旧目录加载时，IDM 会备份并同步匹配的扩展文件。在 Chrome 或 Edge 扩展管理页重新加载一次完整版，回到「浏览器扩展」确认已连接。
4. 旧的 `shandian://` 链接仍受支持。新脚本使用 `idm://add?url=…`。使用外部 AI 工具时，更新其中的 MCP 配置，服务名为 `idm`，可执行路径为 `/Applications/IDM.app/Contents/MacOS/idm-mcp`。IDM 不会改动第三方工具的配置文件。

需要回退时先退出 IDM，确认下载内核已停止。从备份恢复旧应用及其原文件名，原数据目录仍在。恢复旧版后不会自动同步 IDM 新增的任务。

## 本机开发版的字幕钥匙串

没有 Apple 开发者签名时，首次执行 `./script/build_app.sh --install-dev` 会在当前用户的登录钥匙串中生成 IDM 专用的本机签名身份。私钥不可导出，脚本不会安装系统信任根证书。主程序按版本重新签名，访问字幕密钥的小组件在各次安装中保持相同。正式发布包不包含这套本机组件。

请保留 `~/Library/Application Support/IDM-Development/` 和登录钥匙串中的 `IDM Local Development` 身份。目录仅保存签名证书指纹、校验值与组件，不保存字幕密钥。组件缺失或不匹配时安装会停止，避免无意中更换访问身份。

升级后第一次使用旧密钥时，macOS 可能要求授权。IDM 读回并核对新条目，保留旧条目供版本回退。通过新版删除或替换密钥时会清理两份。此前未启用的服务在以后首次使用时各自迁移。临时密钥仍然只在本次运行中有效。只在新版开发版中新保存的密钥不能由旧版或正式版直接使用。

运行 `python3 -B Tests/check_dev_keychain.py` 可用隔离签名身份与随机测试条目检查跨版本读取和调用方验证。

## 高级设置

将指针停在设置项旁的问号上即可查看说明，也可以点按问号展开阅读。定制功能统一放在「设置 → 高级设置」。代理负责网络分流，自定义视频网站名单决定如何解析网页，两项设置互相独立。

### 自定义视频网站

点「添加网站」新增一行，输入域名或粘贴完整网页链接。点「从剪贴板添加」可以一次导入多行。已有网站可直接修改，点行尾的减号移除。点「保存名单」或按 ⌘S 生效，「还原更改」会撤销尚未保存的编辑。

保存时只保留域名，自动去掉开头的 www.、路径和查询参数，跳过重复项和内置视频网站。格式无效的行需要先修正或移除。填写 example.org 会匹配它和所有子域名。要只匹配某个子域名，可以填写 video.example.org。

名单只保存在这台 Mac 上。命中的网页粘贴到 IDM 后会按视频任务解析。IDM 运行时，把鼠标移到较大的网页视频上，点击右上角的 IDM 图标，也可以在完整版扩展面板点「下载这个视频」。两个入口都优先解析当前网页。切换标签、返回浏览器或重新打开扩展面板会更新匹配结果。手动扫描仍可用。网站能否下载取决于视频解析器和网站本身。普通文件直链、种子和内置网站保留原有处理方式。

自动显示按钮时，完整版扩展从本机获取域名摘要，在浏览器内存中匹配。普通网页的地址不会因自动匹配而发送给 IDM。网站在下载前提示会话验证失败并要求重新加载时，IDM 会用新会话重新解析原网页一次。仍然失败时，请刷新网页并确认可以正常播放。

升级到本次完整版扩展后，在浏览器的扩展管理页重新加载一次 IDM 扩展。此后编辑名单无需再重新加载扩展。

### 代理

在「设置 → 高级设置 → 代理」选择连接方式。首次使用默认跟随系统。选择「自定义 HTTP 代理」后，填入代理地址并点「保存地址」，再点「测试连接」。Clash 的混合端口可以直接使用，例如 `127.0.0.1:7890`。测试用 X、YouTube 和 GitHub 的首页检查 HTTPS 连接，单个视频仍可能有登录或地区限制。

自定义代理面向 IDM 访问的所有境外网站，覆盖视频、文件直链、批量打包、字幕服务、模型、组件和更新检查等请求。配置对新请求生效，已创建的下载任务可能沿用原连接。自定义代理离线时不会自动改用直连。

IDM 按目标域名或 IP 地址分流。已识别的国内站点、内网地址和本机服务不使用显式代理，其他公网 HTTP 和 HTTPS 地址交给代理客户端按规则选择出口。未收录的国内域名也会交给代理客户端判断。磁力和 BT 连接不使用此代理，网页上的种子文件仍按下载网址分流。TUN 和系统路由继续有效。外部浏览器及独立程序仍使用各自的网络设置。

## 只同步官方分支

在 `main` 上运行以下命令即可。脚本会从官方远端 `upstream` 获取 `master`，快进本地 `upstream` 分支，再将它推送到自己的 `origin/upstream`。首次运行时若缺少官方远端，脚本会自动添加。

```sh
./script/sync_upstream.py --mirror --push
```

此操作会保留工作区、暂存区和 `main` 上的提交，包括尚未推送的改动。去掉 `--push` 只更新本地分支。如本地或 fork 的 `upstream` 有独立提交，脚本会停止，保留这些提交。

## 评审和选择官方更新

运行 `./script/sync_upstream.py` 获取官方最新提交并预览。只想查看本地已经获取的版本时，下面三个命令都不会联网更新 Git 分支。

```sh
./script/sync_upstream.py --analyze
./script/sync_upstream.py --recommend
./script/sync_upstream.py --history
```

先看所有待评审项，再重点看 P0 至 P2 的候选修复和优化。优先级根据提交标题和文件范围初筛。合并提交按相对第一父提交的净变化计一次。同文件的前置改动值得核对，跨文件依赖还要读代码和测试。使用报告里的官方提交号，至少填 7 位。

### 移植一个或多个修复

将下面的占位符换成实际提交号。预演从已提交的 `main` 开始，使用临时 Git 索引检查冲突，不触碰当前暂存区，不运行测试。选定后在干净的 `main` 上执行移植。

```sh
./script/sync_upstream.py --preview-port <提交号>
./script/sync_upstream.py --port <提交号> --reason '说明选择这项修复的原因'
```

多个提交号用空格分开。脚本在仓库旁创建独立工作树，按官方顺序逐项移植、测试、提交。每个提交对应一个官方来源。Windows 专属文件、官方版本号、更新记录和本地维护规则不自动带入。完整版扩展有改动时递增本地扩展版本。主程序版本和本机安装保持原样。

如果同一个提交改了多个功能，可以用 `--paths` 只取指定文件，或者加 `--stage-only` 停在暂存区按代码块拆分。例如只选视频解析和对应的测试：

```sh
./script/sync_upstream.py --preview-port <提交号> --paths Sources/IDM/VideoSite.swift Tests/IDMTests/VideoSiteTests.swift
./script/sync_upstream.py --port <提交号> --paths Sources/IDM/VideoSite.swift Tests/IDMTests/VideoSiteTests.swift --stage-only
```

遇到冲突、需人工复核的文档、应用身份改动或测试失败时，到脚本打印的移植工作树检查 `git status` 和 `git diff --cached`，只保留需要的改动。解决后用 `git add` 暂存并在该工作树运行 `./script/sync_upstream.py --continue-port`。此流程使用补丁，无需执行 `git merge --abort`。

### 审查并合入

回到原工作区，使用脚本打印的分支名。核对代理、应用身份、升级来源、高级设置、视频悬浮按钮及下载流程，检查是否存在漏掉的依赖。

```sh
git diff main...port/<编号>
./script/sync_upstream.py --finish-port port/<编号>
```

脚本核对两个工作区和分支起点，复测通过后快进本地 `main` 并移除临时工作树及分支。若主线已前进，会保留现场供重新评估。需要推送时单独执行 `git push origin main`。安装时按下节单独更新开发版。

### 跟踪已评审和暂缓的更新

镜像进度取自 Git 引用。评审进度只到连续有决定的最后一项，跳过中间的提交去移植后续修复不会漏报。移植记录随代码一起合入，另有决定时用 `--record` 在干净的 `main` 上追加记录并生成本地提交。例如：

```sh
./script/sync_upstream.py --record <官方提交号> --status deferred --reason '等待前置组件兼容'
./script/sync_upstream.py --record <官方提交号> --status ported --local-commit <本地提交号> --reason '手工适配并通过回归'
```

首次记录时创建 `docs/upstream-history.jsonl`。历史可随仓库同步，脚本用引入记录的提交或显式指定的本地提交建立对应关系。部分移植、暂缓、已回退的提交继续显示在待跟进清单中。状态说明和保护清单见 [AGENTS.md](AGENTS.md)。

## 全量合并

仅在明确需要整个官方版本时使用。全量合并会考虑镜像里的所有改动，包括选择性评审时暂缓或忽略的项目。先预演并检查两侧差异。

```sh
git diff main...upstream/master
git diff upstream/master...main
```

确认后在干净的 `main` 上执行 `./script/sync_upstream.py --merge`，如需同步两条分支到 fork 再加 `--push`。脚本保留官方提交历史，排除明确的 Windows 专属路径。遇到冲突或需要人工复核的改动时停止并保留现场。

## 下载组件与内核构建

`engine/components.lock.json` 固定 Gopeed 基线、补丁、Go 工具链及视频组件版本和摘要。修改组件后运行 `python3 -B script/test_component_checks.py`。首次构建自动生成内核和同名的 `.build.json`，以后打包前还会核对缓存。内核或凭据不匹配时，核对来源后用 `./script/build_engine.sh` 重新编译。需要隔离构建时将 `IDM_ENGINE_DIR` 设为新的绝对路径。指定 `IDM_ENGINE_BIN` 时也必须提供配套凭据。

签名前会核对内核副本和视频组件版本，并在应用资源目录写入 `components.json`。其中内核摘要对应签名前的文件，安装后的文件用代码签名核验。

正式打包前，用 `python3 -B script/review_components.py --output /path/to/review.json` 生成新的核验报告。人工复核各项版本及来源，确定沿用锁定版本后，在报告中将 `decision` 改为 `keep` 并填写 `reason`，再将 `IDM_COMPONENT_REVIEW` 指向这份报告。报告有效期为 24 小时，版本锁变更后需重新核验。正式版仍按本项目的标签、更新日志和 Apple 芯片发布规则构建。开发版无需这份报告。

## 更新本机安装

IDM 只查询[本项目的发布记录](https://github.com/git-qiaozq/IDM/releases)。开发版只提供发布说明，未发布正式版时可查看本机记录。单独更新本机开发版时，在 `main` 上按 [开发版安装说明](AGENTS.md) 更新版本、记录改动并测试，运行 `./script/build_app.sh --install-dev` 即可。

每次安装开发版都会同时更新 `/Applications/IDM.app` 和个人应用目录中的副本 `~/Applications/IDM.app`。两份应用共用任务库和本机端口，日常只启动主安装版。

仅在需要全量合并、安装并推送时，在同一条命令中加入 `--install` 和本次用户能感知的中英文更新说明。下面的两段文字需要按本次实际变更填写。

```sh
./script/sync_upstream.py --merge --push --install '本次中文更新说明' 'Release note in English'
```

只有安装时才递增本地开发版号并添加更新记录。同步脚本使用本机已安装版本、当前源码和上游版本三者中较大的版本号作为起点。安装前会等待 IDM 正常退出。使用仓库自带的安装脚本时，旧应用保存在 `~/Library/Application Support/IDM-Backups/`。如需恢复，退出应用，将备份复制到「应用程序」并去掉文件名末尾的 `.backup`。

完整 Xcode 可运行所有 Swift 测试。仅有命令行工具且缺少 XCTest 时，`./script/test_custom.sh` 会明确提示并运行 Swift Testing 测试。首次在 Apple 芯片 Mac 上构建时，会在本地缓存中准备下载内核和相关工具。可用 `python3 Tests/sync_upstream_test.py` 在临时仓库演练同步。

## 全量合并遇到冲突

- 版本号不同、双方各自在日志顶部新增记录时，脚本会保留定制记录并合入官方日志。合并源码不会改变上一次安装的定制版号。
- 其他冲突会保留合并现场。用 `git status` 查看冲突文件。解决后执行 `git add <已解决的文件>` 和 `./script/test_custom.sh`，测试通过再用中文提交。要放弃本次合并，可在提交前执行 `git merge --abort`。
- 官方新增代理能力时，在系统代理关闭时，验证任意境外域名、视频、文件直链、字幕、封面、更新和镜像均能走自定义代理，检查国内站点、内网与 BT 分流。确认官方功能覆盖需求后再移除重复实现，并迁移本地偏好。合并脚本不会根据关键词自动删除定制功能。
