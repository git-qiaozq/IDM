# IDM 本机开发版安装

用户日常使用安装后的开发版。用户要求安装此项目开发版时，在确认构建和相关测试后，使用 `./script/build_app.sh --install-dev`；它会保留旧安装版并自动刷新已有 Dock 图标。应用正在运行时先保存并退出，不强制关闭。不要把正式版或项目中的临时构建误当作已安装开发版。

首次从旧开发版升级时，核对旧应用、备份、偏好迁移、任务库和扩展版本。保留旧数据目录，保留历史协议和下载内核的兼容字段。开发版的应用标识为 `io.github.git-qiaozq.idm`。应用程序和测试目录分别为 `Sources/IDM` 和 `Tests/IDMTests`。

## 独立主线与官方更新

用户的 fork `origin` 指向 `git-qiaozq/IDM`。`main` 是独立维护的默认分支，日常开发、提交和安装都在这里进行。合入官方更新时，主线只保留 macOS 应用、浏览器扩展及其相关代码和文档。只向 `origin` 推送，不强推。

官方远端 `upstream` 指向 `chenmozhe008/shandian-download`。本地分支 `upstream` 和 `origin/upstream` 只快进到官方 `upstream/master`。用户要求同步官方更新时，默认只更新这条分支。只有用户明确要求合入 `main` 时才执行 `--merge`。

### 定制设置

定制版后续新增的配置统一放入「设置 → 高级设置」，使用独立组件，保持上游其他设置分页的布局。合并后检查原代理设置和自定义视频网站名单是否保留。个人名单只存本机，不写入代码、测试、更新记录或提交说明。用示例域名测试直接粘贴、扩展面板和悬浮按钮按整页解析、文件直链和移除后恢复默认处理。修改完整版扩展时递增扩展版本，运行浏览器扩展测试，安装后重新加载已安装的扩展并核对连接版本。

### 同步与合并

1. 在仓库根目录用 `git status -sb`、`git remote -v` 核对分支、工作区和远端。保留未提交的工作。仅同步 `upstream` 时可留在 `main`，无需切换分支或清理工作区。
2. 合入 `main` 前运行 `./script/sync_upstream.py` 获取官方最新提交并预览。用 `git diff main...upstream/master` 看官方新增改动，用 `git diff upstream/master...main` 看本地改动。只在干净的 `main` 分支执行合并。
3. 合并前检查官方是否已支持独立代理。关闭系统代理时，核对任意境外网站的代理设置是否覆盖视频解析、下载、字幕、封面、文件直链、镜像和更新。验证已识别的国内站点、内网和磁力任务不使用该代理。保留官方尚未覆盖的功能。确认官方实现等效后再迁移本地设置、移除重复实现并回归测试。

### 按用户要求选择操作

| 目标 | 命令 |
| --- | --- |
| 只同步本地和 fork 的 `upstream` | `./script/sync_upstream.py --mirror --push` |
| 只快进本地 `upstream` | `./script/sync_upstream.py --mirror` |
| 只推送已提交的主线改动 | `git push origin main` |
| 合入本地 `main` 并测试 | `./script/sync_upstream.py --merge` |
| 合入 `main` 并同步两个分支到 fork | `./script/sync_upstream.py --merge --push` |
| 合并、安装开发版并同步到 fork | `./script/sync_upstream.py --merge --push --install '本次中文更新说明' 'English release note'` |

单独安装 `main` 时按本页的开发版安装和版本规则操作。用户同时要求合并和安装时才用同步脚本的 `--install`，先核对本机和最近正式版，按下节要求替换两段说明。不推送时去掉 `--push`。脚本会递增版本、更新双语日志、测试、提交并调用 `./script/build_app.sh --install-dev`，无需重复递增或安装。仅同步源码不升级本机应用。应用仅从 `git-qiaozq/IDM` 检查更新。开发版只展示本项目发布说明，禁止通过原仓库的安装包覆盖 IDM。

### 冲突与验证

- 脚本只自动处理能安全合并的版本号和日志差异。发生冲突先看 `git status`，逐处核对并保留定制能力。解决后用 `git add` 暂存相关文件，运行 `git diff --cached --check` 和 `./script/test_custom.sh`，通过后用中文完成合并提交，再继续未完成的步骤。需要撤销本次未提交的合并时用 `git merge --abort`。
- 改动同步脚本后用 `python3 Tests/sync_upstream_test.py` 演练。若命令行工具缺少 XCTest，说明实际运行的测试范围。
- 安装后核对 `/Applications/IDM.app` 的版本、开发版标记、签名和「设置 → 高级设置 → 代理」。同步后核对 `refs/heads/upstream`、`origin/upstream` 与 `upstream/master` 是否一致。推送主线后核对 `origin/main` 与本地 `main`。详见 [CUSTOM.md](CUSTOM.md)。

## 版本与更新记录

- 安装开发版前，核对本机已安装版本和最近正式版，递增 `script/build_app.sh` 的 `APP_VERSION`。在 `CHANGELOG.md` 首节写 `## x.y.z · YYYY-MM-DD（开发版）`，只记录相对上一次安装新增或修复的内容。需要在英文界面显示时，同步 `CHANGELOG.en.md`。
- 更新记录以标题中的「开发版」标记为准。开发版可查看正式发布历史，正式版只显示正式记录。已发布条目的内容保留在原版本下。
- 更新记录必须写成面向普通用户的简短陈述句：只写用户能感知的新增功能或体验修复，**不写代码标识符、CSS 选择器、命令行参数、函数名、反引号、加粗标记或大段技术括号补充**。
- 正式发布时，把上个正式版之后的开发记录汇总到新的正式小节，从中英文日志移除这些开发小节。GitHub 发布说明沿用正式小节的内容。使用 `IDM_RELEASE_BUILD=1` 从干净且与版本标签一致的源码打包，GitHub Release 公开后才算发布，并随手把本机 `/Applications/` 换成刚发布的正式包。

## 提交信息

- **提交信息一律用中文**，标题和正文都写中文，不写英文（GitHub 自动生成的 Merge 提交除外）。本仓库 202 条历史提交里 93% 是中文，惯例是中文，不要按英文习惯自由发挥。
- 发版提交格式：`发布 x.y.z：要点`，冒号后用中文短语概括本次发布的主要变化，多个要点用顿号分隔。
- 普通提交直接用中文陈述做了什么，例如「补充 Mac 缺少 FFmpeg 时的安装步骤」「修复菜单栏下载速度显示」。
- 例外：安装包文件名、附件名、GitHub 发布说明的英文小节（`What's New`）保持英文，因为中文名会被 GitHub 改成 `default.zip`。
