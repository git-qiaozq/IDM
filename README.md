<!-- 搜索关键词：下载工具, 全能下载器, Mac 下载工具, macOS 下载器, 磁力下载, 种子下载, BT 下载, ed2k, 迅雷替代, Mac 迅雷, IDM, 下载没速度, 磁力 0 速度, 云盘离线, PikPak, 视频下载, 双语字幕, ASS 字幕, 网页音频下载, 网页音视频嗅探, B 站下载, YouTube 下载, 抖音下载, 小红书下载, 百度网盘, 阿里云盘, 夸克网盘, UC 网盘, GitHub 加速, Hugging Face 加速, 飞书文档, yt-dlp 图形界面, download manager, macos download manager, magnet downloader, torrent client, ed2k client, yt-dlp gui -->
<div align="center">

<img src="docs/images/icon.png" width="96" alt="IDM 图标">

# IDM

**开源的 macOS 下载工具**

IDM 支持多连接下载、视频解析、网盘转存与浏览器接管。在高级设置里可独立配置代理和自定义视频网站。

[安装 IDM](#快速安装) · [发布记录](https://github.com/git-qiaozq/IDM/releases) · [反馈问题](https://github.com/git-qiaozq/IDM/issues) · [高级设置与分支维护](CUSTOM.md) · [English](README.en.md)

[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Chrome & Edge](https://img.shields.io/badge/Extension-Chrome%20%7C%20Edge-4285F4)

<br>

<img src="docs/images/screenshot-downloading.png" alt="IDM 主界面：多来源高速下载与实时速度曲线" width="880">

<sub>部分截图和演示沿用更名前的界面。</sub>

</div>

---

## 主要功能

- **常用资源全覆盖，连难下的都能下**：支持磁力、BT 种子、ed2k、HTTP 直链，还直接支持 **YouTube、X、新片场、B 站、抖音、Facebook、Instagram、小红书（无水印）、微信视频号**，以及 **百度 / 阿里 / 夸克 / UC 四大网盘**、**Hugging Face 模型仓库批量下载**、**飞书与轻雀文档音视频一键打包**、**音效网站与网页播放中隐藏音视频嗅探**——常见想下载的，一个软件统一管理。
- **多连接提速，冷门资源不死等**：HTTP 大文件自动分段并行、YouTube 4 路分片并发、**GitHub / Hugging Face** 公开文件自动测速选镜像并在中断时换站续传；磁力每次启动合并最新公开 tracker，冷门 BT 一直没速度时可自动转交本机迅雷或 PikPak 云盘离线，下完取回并清理云端副本。
- **外语视频自动配中英双语字幕**：支持最高 4K 与仅音频，勾选字幕自动建独立文件夹；AI 模式先重排 YouTube 碎片断句并统一全片术语，输出带合理字号比例的 `.ass` 双语字幕，打开直接看，不和原英文轨冲突。
- **浏览器扩展一键联动**：搭配 Chrome / Edge 完整版扩展，在网页上点一下就能发给 IDM；支持网页音视频实时侦测与波形试听、页面直链批量抓取，以及网盘和飞书 / 轻雀文档的一键批量保存。
- **原生 Mac 应用**使用 SwiftUI 构建，资料库会将下载内容自动分为电影、视频、网盘和其他文件。你可以定时下载、管理合集，也可以边下边播。正式版支持一键更新。

---

## 快速安装

### macOS 14 及以上

本次正式版仅提供 Apple 芯片安装包。从 [IDM 最新正式版](https://github.com/git-qiaozq/IDM/releases/latest) 下载以 `AppleSilicon.zip` 结尾的文件，解压后将 IDM 拖入「应用程序」。

如需自行构建开发版，请在项目根目录运行以下命令，生成的应用位于 `dist/IDM.app`。

```bash
./script/build_app.sh package
```

本机开发版的安装、备份和恢复流程见 [维护说明](CUSTOM.md)。首次升级请保存任务并退出旧版。IDM 会在首次打开时复制下载记录并导入偏好设置。浏览器完整版扩展需要重新加载一次。

Mac 首次打开若提示「无法验证开发者」，确认安装包来自本项目发布页后，前往「系统设置 → 隐私与安全性」，点「仍要打开」。[Apple 系统说明](https://support.apple.com/zh-cn/102445)

Mac 装好 IDM 就能直接用，下载 YouTube 等网站的高画质视频也无需手动准备组件：IDM 会在下载时自动补齐 FFmpeg 与 Deno（见[视频合并与解析组件](#mac-视频合并与解析组件ffmpeg--deno)）。

### Mac 视频合并与解析组件（FFmpeg / Deno）

FFmpeg 帮 IDM 把分开下载的画面和声音合成一个视频文件；Deno 是解析 YouTube 等网站所需的 JS 运行时。**两者都不需要你手动安装**：IDM 在下载视频时会自动检测并补齐，状态可在「设置 → 下载」里查看。

只有自动补齐失败时，下载才会提示「缺少 FFmpeg」或「缺少 YouTube 解析组件」。此时按下面的顺序处理：

1. **先点应用内的一键补齐**：打开「设置 → 下载」，点「一键补齐组件」。若组件下载失败，在「设置 → 高级设置 → 代理」检查连接后重试。
2. **仍失败时让 Agent 帮忙**：用 Codex、Claude Code 等有本机权限的 Agent 时，把这句发给它：「我用 Mac 下载视频，IDM 提示缺少 FFmpeg。请检查有没有安装；需要安装时先告诉我，确认后帮我装好并验证。」
3. **自己用 Homebrew 装**：在 Mac 上按 ⌘ + 空格，搜索并打开「终端」，输入 `brew install ffmpeg`，按回车。IDM 会自动识别 `/opt/homebrew/bin` 与 `/usr/local/bin` 下的 FFmpeg。如果提示找不到 `brew`，macOS 15 及以上可先双击安装 [Homebrew 官方发布页](https://github.com/Homebrew/brew/releases/latest)里的 `.pkg` 安装包，然后重新打开「终端」再运行一次命令。macOS 14 可以请 Agent 帮忙选择兼容的 FFmpeg。

装好后重试这条视频即可。

<details>
<summary>FFmpeg 始终装不上时会怎样</summary>

IDM 不会直接失败，而是自动改用已合好的单文件音视频流，下载照常完成。但要注意这些差异：

- **画质上限受限**：YouTube、B 站等站点的高清流（1080p 及以上）只提供画面与声音分离的流，需要 FFmpeg 合并；已合好的单文件通常最高只到 720p。所以没有 FFmpeg 时，即使选了 1080p 或更高，实际拿到的往往只有 720p，且不会报错提示。
- **音频不转码**：纯音频下载不再转成 m4a，可能得到 webm / opus 等格式，部分播放器不认。
- **字幕无法内嵌**：字幕会以外挂文件形式保存，而不是封进视频里。
- **封面可能缺失**：站点封面取不到时，无法从视频里截帧。

因此建议把 FFmpeg 装上，尤其是常下高清视频的情况。

</details>

也可使用 [Mac 安装脚本](script/install.sh)。脚本只从 IDM 仓库下载对应芯片的安装包。

### 安装 Chrome / Edge 浏览器扩展

需要从网页下载视频、网盘或文档内容时，再按下面的步骤安装浏览器扩展。

- **完整版（推荐，支持视频、网盘、文档与嗅探）**：在应用内打开「浏览器扩展」引导页，点「手动安装」，在浏览器扩展页开启「开发者模式」后把 `BrowserExtension` 文件夹拖入即可，随应用自动更新。
- **商店版**。IDM 的商店版尚未上架，已安装的原项目商店版仍可发送文件链接和种子。

| 能力 | 完整版（推荐） | 商店版 |
| --- | :---: | :---: |
| 右键发送文件链接 / 自动接管网页下载（5 MB+） | ✓ | ✓ |
| 点击种子文件直接交给应用 | ✓ | ✓ |
| 磁力、ed2k 链接接管 | ✓ | — |
| 视频页悬浮下载图标（自定义视频网站 / YouTube / X / 抖音 / 小红书 / 新片场 / 视频号 / Facebook / Instagram / 光厂 / Pixabay） | ✓ | — |
| 阿里云盘 / 夸克网盘 / UC 网盘页面「IDM 下载」按钮 | ✓ | — |
| Hugging Face 模型 / 数据集仓库按文件夹批量勾选下载 | ✓ | — |
| 网页音视频实时侦测、波形试听与批量保存 | ✓ | — |
| 飞书 / 轻雀文档原始音视频扫描与批量下载 | ✓ | — |
| 页面下载链接批量抓取 | ✓ | — |

---

## 界面与演示

### 1. 视频下载与双语字幕

下载视频时选择 **AI 翻译（中外双语）**，IDM 会生成中文在上、原文在下的双语字幕。无字幕轨的视频也可用已配置的本机语音识别工具转写。

在「设置 → 高级设置 → 字幕翻译」可以选择题材和翻译模式。默认自动判断题材，精细模式会复核更多译句，在合并英文短句时抽查镜头切换。快速模式保留关键检查。两种模式都沿用「视频字幕」中选择的翻译服务。

右键点击已完成的视频，可导出或恢复备份的外语原字幕。以 IINA 为默认播放器时，从 IDM 打开视频会优先选中同目录的双语字幕。即使视频内嵌了原文字幕，也可以直接观看双语版本，播放中可自行切换。

<div align="center">
<img src="docs/images/subtitle-translation-comparison-nasa.png" alt="同一帧 00:09.50 字幕处理前后对比：左侧碎片残句的原始自动字幕，右侧干净规范的中英双语 ASS" width="880">

<sub>同一帧 00:09.50 实测对比（NASA 官方公版短片 <em>The Europa Concept</em>）：左侧原始自动字幕跨段截断，右侧为重排断句后的中英双语 ASS（<a href="https://www.youtube.com/watch?v=224QFgY9PTM&t=9s">示例视频</a>）</sub>
</div>

- 支持 **本机 Ollama（免费离线）** 及 DeepSeek、Kimi、通义千问、豆包、智谱 GLM、OpenAI、Gemini、Claude 等接口，默认关闭或降低思考档位以提速省费，点「测试连接」可自动拉取最新模型列表并验证当前模型可用。
- 也支持「只下载原字幕」（离线结构清理，不调 AI）或「仅下载音频（M4A）」。

### 2. 冷门 BT 没速度时自动离线接力

BT 或磁力任务长期没人做种、一直没速度时，可自动转交本机迅雷或已关联的 PikPak 云盘离线，下完拉回原保存目录并自动清理云端临时副本。

<div align="center">
<img src="docs/images/demo-rescue.gif" alt="冷门 BT 没速度时自动转交云盘离线并取回本机" width="760">
</div>

### 3. 网页音视频嗅探、文档附件与批量抓链

完整版扩展的「视频侦测」默认关闭，工具栏显示原图标。在扩展面板顶部开启后，图标右下角会出现绿色圆点，并立即扫描当前页面。关闭后，绿点和所有标签页的视频悬浮下载按钮都会消失。开关在本次浏览器会话内生效，重启浏览器后恢复关闭，不影响下载接管和正在下载的任务。

- **网页音视频嗅探**：在扩展里开启侦测后播放网页内容，可按原名捕获音视频，支持看波形试听并批量保存。
- **飞书 / 轻雀文档音视频**：扫描整篇文档中的原始音视频附件，保留原文件名保存（多选自动放进同一文件夹）。
- **页面链接批量抓取**：提取当前页面的 MP4、MP3、ZIP、磁力、ed2k 链接，勾选后一次加入下载队列。

<div align="center">
<img src="docs/images/workflow-batch.gif" alt="浏览器扩展批量抓取网页链接并加入下载队列" width="760">
</div>

### 4. 自动分类资料库与边下边播

已完成的任务按电影、视频、网盘、其他文件自动归类，支持**边下边播**、批量管理与合集文件抽屉。关掉窗口后仍在后台下载，菜单栏实时显示速度。

<div align="center">
<img src="docs/images/screenshot-library.png" alt="IDM：自动分类电影资料库" width="880">
</div>

### 5. 网盘文件批量下载

以夸克个人网盘为例。勾选两个文件，点网页工具栏里的「IDM 下载」，两个任务就会出现在 IDM 队列中。阿里云盘和 UC 网盘的个人网盘页面也支持这个入口，需要安装 Chrome / Edge 完整版扩展。

<div align="center">
<img src="docs/images/workflow-cloud-drive.gif" alt="示例操作，在夸克个人网盘中勾选两个文件，点击 IDM 下载后，两项任务进入 IDM 队列" width="760">

<sub>网盘批量下载操作演示 · 使用示例文件</sub>
</div>

---

## 支持的下载来源

### 视频与字幕

| 来源 | 下载方式 |
| --- | --- |
| X | 在信息流或帖子页点击视频右上角的 IDM 图标，选择画质、音频和保存位置，确认后下载。总大小为估算值时会标注「约」。 |
| YouTube、B 站、Facebook、Instagram、微博、豆瓣预告片、西瓜视频、快手、Vimeo | 复制链接粘贴，或在浏览器扩展中一键发送；默认最高画质（优先 H.264 / AAC） |
| 抖音、小红书、新片场、光厂、Pixabay | 在浏览器打开视频页，点视频上的 IDM 图标或在完整版扩展面板下载（支持无水印与作品自动命名） |
| 微信视频号 | 复制分享链接后点「下载视频号」，完整版扩展会通过已登录的腾讯元宝后台解析 |

### 网盘直下（免装客户端）

| 来源 | 下载方式 |
| --- | --- |
| 百度网盘分享 | 粘贴分享链接与提取码，首次授权官方 [bdpan](https://github.com/baidu-netdisk/bdpan-storage) 后直接保存并自动清理云端转存 |
| 阿里云盘、夸克网盘、UC 网盘 | 在网页版个人网盘勾选文件，点完整版扩展注入的「IDM 下载」按钮直下 |
| 其他网盘直链 | 直接粘贴直链，或配合 [LinkSwift](https://github.com/hmjz100/LinkSwift) 发送 |

[查看网盘批量下载演示](#5-网盘文件批量下载)

### 通用协议与开源资源

| 来源 | 下载方式 |
| --- | --- |
| 磁力链接、BT 种子、ed2k、HTTP / HTTPS 直链 | 复制粘贴、拖入 `.torrent` 文件，或由扩展自动接管网页下载 |
| GitHub / Hugging Face 公开文件与模型仓库 | 粘贴链接自动两轮测速选最快镜像，中途断开自动换站续传；Hugging Face 仓库支持在扩展中按目录树批量勾选下载 |

### 文档与网页媒体

| 来源 | 下载方式 |
| --- | --- |
| 飞书文档 / 知识库音视频 | 打开文档点完整版扩展，或粘贴文档链接批量下载（首次需授权官方 [lark-cli](https://github.com/larksuite/cli)） |
| 轻雀文档音视频 | 打开文档后在完整版扩展点「扫描当前页面」，勾选原始附件保存 |
| 网页音视频与批量直链 | 扩展开启「侦测本页面音视频」或「批量抓取页面下载链接」 |

---

## 下载性能

- **磁力起速快**：每次启动合并最新公开 tracker 并固定 BT 监听端口，实测公开片源 5–18 秒开始下载。
- **HTTP 多连接并行**：大文件按 ≥ 20 MB 自动分段并行；遇到限流（429）或临时错误（5xx）自动退避重试。
- **视频 4 路分片并发**：YouTube 等分片流采用 4 路并发，实测速度从 1.4–1.6 MiB/s 提升至 3.4–4.1 MiB/s。
- **按域名自动分流代理**。境外网站可以使用自定义代理或跟随系统。已识别的国内站点、局域网和 BT 任务不使用自定义代理。

---

## 常见问题

- **macOS 打开提示「无法验证开发者」**：确认安装包来自本项目发布页后，前往「系统设置 → 隐私与安全性」，点「仍要打开」。
- **Mac 下载视频时提示找不到 FFmpeg 或无法合并音视频**：IDM 会自动补齐组件，失败时查看 [视频合并与解析组件](#mac-视频合并与解析组件ffmpeg--deno)。
- **境外网站或更新服务连不上时**，在「设置 → 高级设置 → 代理」选择自定义 HTTP 代理，填入 Clash 的混合端口并测试连接。
- **控制不了本机迅雷**：在「系统设置 → 隐私与安全性 → 辅助功能」里勾选 IDM（已勾选仍无效时关掉重开一次）。
- **修改默认保存路径**：在「设置 → 通用」中可按磁力/种子、视频平台、其他文件分别指定保存目录。

---

## 进阶：接入 AI 工具（MCP）与从源码构建

### 接入 AI 工具（MCP，可选）

IDM 的服务名为 `idm`。旧配置请将可执行路径更新为 `/Applications/IDM.app/Contents/MacOS/idm-mcp`。

内置本机 MCP 服务（仅在本机运行，支持提交任务、查进度、暂停和继续，**不能删除任务或文件**）。在「设置 → AI 工具」复制配置即可接入：

| AI 工具 | 接入方式 |
| --- | --- |
| **Claude Code / Codex / Gemini CLI** | 在终端执行复制的安装命令 |
| **ChatGPT 桌面版** | 设置 → MCP servers → Add server（STDIO），粘贴命令路径 |
| **Claude Desktop / Cursor / VS Code / Trae / Windsurf** | 在各自 MCP 配置文件中粘贴生成的 `mcpServers` JSON |

### 从源码构建

```bash
./script/test_custom.sh
./script/build_app.sh package   # 打包为 dist/IDM.app
```

下载内核补丁位于 `engine/shandian-gopeed-v1.9.3.patch`（含重启免重校验、全局限速、边下边播、限流退避重试等）。首次构建会按需准备 Go 工具链及下载内核。

---

## 致谢与声明

IDM 由 [@git-qiaozq](https://github.com/git-qiaozq) 独立维护，基于 [@chenmozhe008 的闪电全能下载](https://github.com/chenmozhe008/shandian-download) 开发，沿用原项目的 GPL-3.0 许可。

- **致谢**：[Gopeed](https://github.com/GopeedLab/gopeed)（下载内核）· [yt-dlp](https://github.com/yt-dlp/yt-dlp)（视频解析）· [FFmpeg](https://ffmpeg.org)（音视频封装）
- **声明**：本软件仅供个人下载有权获取的内容，请遵守各平台服务条款与当地法律法规；实际下载权限、画质、字幕轨与速度取决于目标站点及网络条件；使用在线 AI 字幕服务时，字幕文本会发送至你自行配置的服务商。README 截图与演示动图使用示例数据。
- **许可证**：[GPL-3.0](LICENSE)
