<div align="center">

<img src="docs/images/icon.png" width="96" alt="IDM icon">

# IDM

**An open-source download manager for macOS**

Manage multi-connection downloads, videos, cloud storage and browser downloads in one app. Advanced settings let you choose a proxy and add custom video sites.

[Install IDM](#quick-install) · [Releases](https://github.com/git-qiaozq/IDM/releases) · [Report an issue](https://github.com/git-qiaozq/IDM/issues) · [简体中文](README.md)

[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Chrome & Edge](https://img.shields.io/badge/Extension-Chrome%20%7C%20Edge-4285F4)

<br>

<img src="docs/images/screenshot-downloading.png" alt="IDM: active queue and live speed curve" width="880">

<sub>Some screenshots and demos show the previous name.</sub>

</div>

---

## Features

- **Downloads almost everything — including the hard ones**: Alongside magnet links, `.torrent` files, ed2k, and HTTP direct links, IDM handles **YouTube, X, Bilibili, Douyin, Facebook, Instagram, Xiaohongshu (watermark-free), Xinpianchang, WeChat Channels**, **Baidu / Aliyun / Quark / UC Drives**, **Hugging Face model repository batch downloads**, **Feishu & Qingque Docs original media**, and **sound-effect / hidden web audio & video sniffing** — all managed in one app.
- **Fast by default, even on stalled torrents**: Multi-connection HTTP chunking, 4-way concurrent video fragments, automatic mirror racing for **GitHub & Hugging Face** with failover resume, fresh BitTorrent trackers with a fixed port, and automatic route switching to local Thunder or PikPak cloud offline when a torrent stalls at 0%.
- **4K video with clean bilingual ASS subtitles**: Automatically saves video and subtitles into a dedicated folder. AI mode re-segments fragmented YouTube captions, keeps terminology consistent across the video, and writes a single styled bilingual `.ass` file ready to play without track conflicts.
- **One-click browser extension**: Click once in Chrome or Edge to send videos, cloud drive files, Feishu/Qingque attachments, sniffed web audio (with waveform preview), or bulk page links straight to IDM.
- The **native Mac app** uses SwiftUI and automatically sorts downloads into movies, videos, cloud drive files, and other files. You can schedule downloads, manage collections, and watch videos while they download. Release builds support one-click updates.

---

## Quick Install

### macOS 14 or later

This release is for Macs with Apple silicon only. Download the file ending in `AppleSilicon.zip` from the [latest IDM release](https://github.com/git-qiaozq/IDM/releases/latest). Unzip the package and move IDM to Applications.

To build a development copy locally, run the following command from the project root. It creates `dist/IDM.app`.

```bash
./script/build_app.sh package
```

Save your tasks and quit the previous app before upgrading. IDM copies the previous download library and imports your preferences on first launch. Reload the full browser extension once. See the [maintenance guide in Chinese](CUSTOM.md) for backup and recovery instructions.

If macOS cannot verify the developer on first launch, confirm you downloaded the app from this project’s release page. Then open System Settings → Privacy & Security and choose Open Anyway. [Apple's instructions](https://support.apple.com/en-us/102445)

You can start using IDM as soon as it’s installed, including high-quality video from sites such as YouTube. IDM fetches FFmpeg and Deno for you when needed (see [video merging and parsing components](#mac-video-merging-and-parsing-components-ffmpeg--deno)).

### Mac video merging and parsing components (FFmpeg / Deno)

IDM uses FFmpeg to combine separate picture and sound tracks into one video file, and Deno as the JS runtime needed to parse sites such as YouTube. **You do not need to install either one yourself.** IDM detects and fetches them automatically when a video download starts, and you can check their status under Settings → Downloads.

A download reports that FFmpeg is missing, or that the YouTube parsing component is missing, only when that automatic fetch fails. Work through these steps in order:

1. **Use the in-app button first.** Open Settings → Downloads and choose Fetch components. If this fails, check Settings → Advanced → Proxy and retry.
2. **Ask an agent if it still fails.** With a local agent such as Codex or Claude Code, send it this request. “IDM says FFmpeg is missing on my Mac. Check whether it’s installed. If it needs installing, tell me first. Once I confirm, install it and verify that it works.”
3. **Install it yourself with Homebrew.** Press ⌘ + Space, search for Terminal, and open it. Type `brew install ffmpeg` and press Return. IDM picks up FFmpeg from `/opt/homebrew/bin` and `/usr/local/bin` automatically. If Terminal can’t find `brew`, on macOS 15 or later you can install the `.pkg` from the [official Homebrew release page](https://github.com/Homebrew/brew/releases/latest). Then reopen Terminal and run the command again. On macOS 14, ask your agent to help choose a compatible FFmpeg build.

Retry the download once a component is in place.

<details>
<summary>What happens if FFmpeg cannot be installed</summary>

IDM does not fail. It falls back to single-file streams that already contain picture and sound, and the download completes normally. Expect these differences:

- **Resolution is capped.** Sites such as YouTube and Bilibili offer 1080p and above only as separate picture and sound streams, which need FFmpeg to merge. Single-file streams usually top out at 720p, so choosing 1080p or higher without FFmpeg generally still yields 720p, with no error to warn you.
- **Audio is not transcoded.** Audio-only downloads are no longer converted to m4a, so you may get webm or opus, which some players cannot open.
- **Subtitles are not embedded.** They are saved as sidecar files instead of being muxed into the video.
- **Covers may be missing.** When a site cover is unavailable, IDM cannot capture a frame from the video itself.

Installing FFmpeg is therefore worthwhile, especially if you download high-quality video often.

</details>

The [Mac installer](script/install.sh) can also download the appropriate package from this repository.

### Chrome / Edge Extension

Install the browser extension when you want to download videos, cloud-drive files, or document media from a web page.

- **Full version (recommended — unlocks video, cloud drives, docs & sniffing)**: Open the **Browser Extension** guide inside IDM, click **Install manually**, enable **Developer mode** in your browser, and drag the `BrowserExtension` folder onto the extensions page. Updates automatically with the app.
- **Store version**. IDM has no store listing yet. Existing store extensions can still send direct links and torrents.

| Capability | Full (Recommended) | Store |
| --- | :---: | :---: |
| Right-click send & auto-takeover for web downloads (5 MB+) | ✓ | ✓ |
| Clicked `.torrent` files sent straight to IDM | ✓ | ✓ |
| Magnet & ed2k link takeover | ✓ | — |
| Floating IDM download icon on videos (custom video sites, YouTube, X, Douyin, Xiaohongshu, Xinpianchang, WeChat Channels, Facebook, Instagram, VJshi, Pixabay) | ✓ | — |
| Aliyun / Quark / UC Drive toolbar download button | ✓ | — |
| Hugging Face model / dataset repository folder-tree batch selection | ✓ | — |
| Web audio/video sniffing, waveform preview & bulk saving | ✓ | — |
| Feishu & Qingque Docs original media scan & batch download | ✓ | — |
| Bulk page link extraction | ✓ | — |

---

## Screenshots & Demos

### 1. Video Downloads & Bilingual Subtitles

Select **AI translation (Bilingual)** to create subtitles with Chinese above the original text. For videos without subtitles, you can transcribe the audio with a local speech recognizer you have configured.

Choose the genre and translation mode in **Settings → Advanced → Subtitle Translation**. By default, IDM detects the genre and uses Detailed mode to review more lines and sample scene changes when joining short English captions. Fast mode keeps the essential checks. Both use the service selected in Subtitles.

Right-click a completed video to export or restore its backed-up original subtitles. When IINA is your default player, opening a video from IDM selects the matching bilingual subtitle file even if the video contains embedded subtitles. You can switch tracks during playback.

<div align="center">
<img src="docs/images/subtitle-translation-comparison-nasa-en.png" alt="Before and after subtitle processing at 00:09.50: fragmented auto-captions vs clean bilingual ASS" width="880">

<sub>Real comparison at 00:09.50 (NASA public-domain trailer <em>The Europa Concept</em>): fragmented raw captions on the left vs. re-segmented bilingual ASS on the right (<a href="https://www.youtube.com/watch?v=224QFgY9PTM&t=9s">sample video</a>)</sub>
</div>

- Works with **local Ollama (free & offline)** as well as DeepSeek, Kimi, Qwen, Doubao, GLM, OpenAI, Gemini, and Claude; **Test Connection** fetches the latest model list at zero cost.
- Also supports **Original subtitles only** (local cleanup, no AI) and **Audio only (M4A)**.

### 2. Automatic Route Switching for Stalled Torrents

When a magnet or BitTorrent task has no active peers and stalls at 0%, IDM hands it off to a local Thunder client or PikPak cloud offline download, pulls the completed files back to your save folder, and cleans up temporary cloud copies automatically.

<div align="center">
<img src="docs/images/demo-rescue.gif" alt="Stalled torrent handed to cloud offline download and pulled back locally" width="760">
</div>

### 3. Web Media Sniffing, Document Attachments & Bulk Links

**Video detection** is off by default in the full extension. Turn it on at the top of the popup to scan the current page immediately. A green dot appears at the bottom right of the toolbar icon. Turning detection off removes the dot and hides floating video download buttons across all tabs. Detection turns off when you restart the browser. Download takeover and active downloads are unaffected.

- **Web audio & video sniffing**: Enable detection in the extension, press play, preview captured items with a waveform, and save with original filenames.
- **Feishu & Qingque Docs**: Scan full documents for original audio/video attachments and batch-save them into one folder.
- **Bulk link extraction**: Scan any page for MP4, MP3, ZIP, magnet, and ed2k links and queue selected items in one click.

<div align="center">
<img src="docs/images/workflow-batch-en.gif" alt="Bulk-extract links from a web page and queue downloads" width="760">
</div>

### 4. Auto-Sorted Library & Streaming While Downloading

Completed tasks are organized into Movies, Videos, Cloud Drive, and Other Files, with **stream-while-downloading**, multi-select batch actions, folder drawers, and live download speeds in the menu bar.

<div align="center">
<img src="docs/images/screenshot-library.png" alt="IDM: auto-sorted movie library" width="880">
</div>

### 5. Batch Downloads from a Cloud Drive

In this Quark Drive example, select two files and click **Download with IDM** in the toolbar to send both to the queue. Personal drives on Aliyun and UC offer the same entry point with the full Chrome / Edge extension.

<div align="center">
<img src="docs/images/workflow-cloud-drive-en.gif" alt="Example workflow showing two files selected in Quark Drive and sent to the IDM download queue" width="760">

<sub>Cloud drive batch-download demonstration with sample files</sub>
</div>

---

## Supported Sources

### Video & Subtitles

| Source | How to Add |
| --- | --- |
| X | Click the IDM icon on a video in your feed or on a post. Choose the quality, audio options and save location, then confirm. Estimated sizes are labeled “about”. |
| YouTube, Bilibili, Weibo, Douban trailers, Xigua, Kuaishou, Vimeo | Copy & paste or send via the browser extension; highest quality by default (H.264 / AAC preferred) |
| Douyin, Xiaohongshu, Xinpianchang | Click the floating IDM icon on the video or choose **Download this video** in the full extension (watermark-free where available) |
| WeChat Channels | Copy the share link and click Download. The full extension resolves the video in the background using your signed-in Tencent Yuanbao session |

### Cloud Drives (No Desktop Client Needed)

| Source | How to Add |
| --- | --- |
| Baidu Netdisk shares | Paste share link + access code; authorize official [bdpan](https://github.com/baidu-netdisk/bdpan-storage) once, then save locally with auto cloud cleanup |
| Aliyun Drive, Quark Drive, UC Drive | Select files in the web drive and click the **Download with IDM** toolbar button injected by the full extension |
| Other direct cloud links | Paste direct links directly or send via [LinkSwift](https://github.com/hmjz100/LinkSwift) |

[Watch the cloud drive batch-download demo](#5-batch-downloads-from-a-cloud-drive)

### Protocols & Open Source

| Source | How to Add |
| --- | --- |
| Magnet links, `.torrent` files, ed2k, HTTP / HTTPS direct links | Paste, drag in `.torrent` files, or let the extension take over browser downloads |
| GitHub & Hugging Face public files | Paste the URL to automatically race public mirrors and resume seamlessly on failover |

### Docs & Web Media

| Source | How to Add |
| --- | --- |
| Feishu Docs & Wiki media | Open the full extension on the doc or paste the doc URL (requires authorized official [lark-cli](https://github.com/larksuite/cli)) |
| Qingque Docs media | Click **Scan Current Page** in the full extension to batch-save original audio/video attachments |
| Web audio/video & page links | Use **Detect Media on This Page** or **Scan Page for Download Links** in the full extension |

---

## Performance

- **Fast magnet start**: Merges fresh public trackers on launch with a fixed BitTorrent listening port (5–18s start on public-domain test torrents).
- **Multi-connection HTTP**: Splits large files into parallel chunks (≥ 20 MB each) with automatic backoff on HTTP 429 / 5xx.
- **4-way concurrent video fragments**: Raises YouTube throughput from 1.4–1.6 MiB/s to 3.4–4.1 MiB/s in testing.
- **Per-domain proxy routing** lets you use a custom or system proxy for overseas sites. Known mainland Chinese sites, local addresses and BitTorrent tasks bypass the custom proxy.

---

## FAQ

- **macOS "Unidentified developer" warning**: Confirm you downloaded the app from this project’s release page, then allow it once in **System Settings → Privacy & Security → Open Anyway**.
- **IDM cannot find FFmpeg or merge video and audio on Mac**. IDM fetches components automatically; if that fails, see [video merging and parsing components](#mac-video-merging-and-parsing-components-ffmpeg--deno).
- **If overseas sites or updates are unreachable**, choose a custom HTTP proxy under Settings → Advanced → Proxy and test the connection.
- **Cannot control local Thunder**: Enable IDM under **System Settings → Privacy & Security → Accessibility** (toggle off and on if already enabled).
- **Change default save folders**: Configure separate folders for torrents, video sites, and other files under **Settings → General**.

---

## Advanced: Local MCP & Building from Source

### Built-in Local MCP (Optional)

Use the server name `idm`. Update existing configurations to point to `/Applications/IDM.app/Contents/MacOS/idm-mcp`.

IDM ships a local-only MCP server so AI tools can add downloads, inspect progress, pause, and resume — **without ever deleting tasks or local files**. Copy the ready-made config from **Settings → AI Tools**:

| AI Tool | Setup |
| --- | --- |
| **Claude Code / Codex / Gemini CLI** | Run the copied command in Terminal |
| **ChatGPT Desktop** | Settings → MCP servers → Add server (STDIO), paste the copied command path |
| **Claude Desktop / Cursor / VS Code / Trae / Windsurf** | Paste the generated `mcpServers` JSON into your MCP config |

### Building from Source

```bash
./script/test_custom.sh
./script/build_app.sh package   # Package dist/IDM.app
```

The patched engine diff lives in `engine/shandian-gopeed-v1.9.3.patch` (skip re-verification on relaunch, global speed limit, stream-while-downloading, HTTP backoff/retry). The build script prepares the Go toolchain and engine as needed.

---

## Credits & License

IDM is maintained by [@git-qiaozq](https://github.com/git-qiaozq) and is based on [Shandian Download Manager by @chenmozhe008](https://github.com/chenmozhe008/shandian-download) under GPL-3.0.

- **Credits**: [Gopeed](https://github.com/GopeedLab/gopeed) (download engine) · [yt-dlp](https://github.com/yt-dlp/yt-dlp) (video extraction) · [FFmpeg](https://ffmpeg.org) (muxing)
- **Notice**: Download only content you have the right to access, and follow each site's terms of service and applicable laws. Availability, quality, subtitle tracks, and speeds depend on the target service and your network. When using an online AI subtitle provider, subtitle text is sent to the provider you configure. Screenshots and demos use sample data.
- **License**: [GPL-3.0](LICENSE)
