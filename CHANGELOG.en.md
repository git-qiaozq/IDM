# What's New

## 1.3.3 · 2026-12-26

- Fixed an issue where IINA could open behind IDM when playing a video with bilingual subtitles from Completed. The new video comes to the front even when other videos are open.
- Closing the main IDM window keeps the most recently opened IINA video in front.

## 1.3.2 · 2026-12-26

- Fixed an issue that made two sets of bilingual subtitles appear at once on some videos. IDM now removes duplicate caption layers before translation to avoid translating the same line twice.
- Keeps distinct lines spoken at the same time, captions in different positions and dialogue repeated later.
- Updating leaves existing subtitles unchanged. To fix an affected video, right-click it in Completed and translate it again.

## 1.3.1 · 2026-12-26

- Fixed an issue where IINA could select a single-language track when opening a video from IDM. Bilingual subtitles now take priority even when a video has embedded subtitles or multiple external tracks.
- You can switch tracks in IINA during playback. IDM preserves the original subtitles and your player preferences.

## 1.3.0 · 2026-12-26

- The video hover button retries when the extension is waking up or the connection drops. Retries of the same click do not add a second task. Error messages explain how to proceed.
- Improved download buttons on pages that were already open during an extension update, reducing duplicate loading and errors.
- Subtitle translation recognizes film and TV dialogue, technical demos and interviews. Choose a genre and switch between Fast and Detailed in Settings → Advanced → Subtitle Translation.
- Improved subtitle phrasing and line breaks. Detailed mode samples scene changes to help keep the second half of a sentence from appearing too early.
- Improved checks for numbers, percentage changes, commands and negation. IDM corrects some swapped translations and skips review alerts for reading speed or line length alone.
- Export and restore original subtitles in more languages, including Japanese and Korean. When translating again after a restore, IDM hides the unchanged original track and keeps any edits you made.
- When IINA is your default player, opening a video with multiple external subtitle tracks from IDM prioritizes the bilingual track.
- Translating from the context menu now shows a clear notice when speech recognition finds no dialogue and skips subtitle generation.

## 1.1.0 · 2026-12-20

- IDM waits for active tasks to finish before updating or reopening to change languages. You can cancel while waiting.
- If an extension update fails, IDM restores the previous files. Locally signed releases show how to upgrade while keeping saved subtitle keys available.
- When you quit during a download, transcription, translation or export, you can keep tasks running in the background. The warning also works before the main window opens.
- The menu bar shows download stages and subtitle progress. Click a task to find it in the list. Turn on notifications to get an alert when translation finishes.
- Fixed early subtitles and brief flashes of the first word after a pause. Chinese subtitles wrap at phrase boundaries when possible. Translating again or exporting for editing keeps the original text intact.
- Export the original English track separately from bilingual subtitles. When exporting a video with subtitles, IDM can install missing video tools and resume the export.
- The full extension supports signed-in Vimeo downloads and quality selection. Use the hover button or Scan Page for Vimeo and YouTube videos embedded on other sites.
- New YouTube tasks fetch the video title and check again for captions when none are listed. Fixed incorrect links for home page previews.
- IDM numbers videos in X and Instagram posts and groups them in one folder. The X hover button tracks the visible video so you can download it individually.
- Improved title and quality detection on Xinpianchang and added Douban trailer downloads. The full extension can send installers and archives from GitHub release pages directly to IDM.
- Choose quality, subtitles and a destination again when retrying a video. New tasks no longer inherit Audio Only. Open the original video page from a failed task when sign-in is required.
- On-demand videos retry once after a connection drops, keeping your proxy settings. Baidu Netdisk better preserves partial downloads and transfer records. Fixed an issue starting some Quark Drive downloads.
- Double-clicking an archive or script selects it in Finder to prevent accidental extraction or execution.

## 1.0.0 · 2026-12-15

- Select multiple tasks or all matching search results in Completed and each Library category. Before removing tasks, choose whether to move their files to the Trash.
- On-demand videos, including those from custom sites, show a percentage and total size when available. Estimates are marked as approximate. Hover over the percentage to see the time remaining.
- Fixed overly optimistic completion times for concurrent downloads. Each batch now sends one notification when it finishes.
- Choose quality, audio options and a destination before downloading from the IDM button in an X feed or post. Fixed downloads for some video cards.
- Improved video selection on YouTube and Facebook and reduced duplicate tasks from the browser. Video detection in the full extension is off by default. A green dot indicates when it is on.
- Improved bilingual subtitle segmentation, layout and timing. Keep earlier translations when translating again and look for matching Simplified Chinese subtitles for movies and shows.
- Use a temporary translation key or save it in the Mac keychain. When AI subtitle translation is enabled, IDM activates the selected service’s saved key at launch.
- Local AI assistants can translate subtitles, check task progress and review subtitle settings. Copy setup instructions directly from Agent Tools.
- Closing the last window hides the Dock icon while downloads continue. Reopen IDM from the menu bar to restore the icon.
- Updated the download engine and video extractor, improved task history protection and strengthened component checks. Right-click a failed task to export redacted diagnostics locally.

## 0.23.0 · 2026-12-13

- On first launch, IDM imports your downloads, settings, and website list from Shandian Download. Existing download links still work.
- Paste links or drop torrent files on the home screen. IDM remembers your window size, and Settings fits smaller screens more comfortably.
- Pause and resume videos and files from Baidu Netdisk, Quark Drive, and Aliyun Drive individually or in groups. Recoverable Baidu tasks stay paused after restarting IDM. Incomplete files may restart from the beginning.
- Install the official Baidu Netdisk tool and sign in or switch accounts in Cloud Drives settings. You can also sign in when opening a share link and continue selecting files.
- Advanced Settings lets you configure and test a proxy for overseas sites and add custom video sites in bulk. Recognized domestic sites, local networks, and magnet downloads keep their existing connections.
- Pause video detection in the full browser extension to hide floating download buttons across all tabs. A small pause badge appears on the toolbar. Turn detection back on to rescan the current page immediately.
- Download a selected video directly from your X feed. Fixed missing download buttons on portrait videos and after switching videos on YouTube.
- Manage local translation and transcription models in Video Subtitles settings. Long videos get faster subtitle translation, better recovery of missed lines, and more readable bilingual subtitles.
- Improved download reliability and automatic setup of video tools. IDM keeps subtitles as separate files when the merging tool is unavailable.

## 0.22.75 · 2026-12-09

- Preview Baidu Netdisk shares before downloading: check the link, list internal files and total size, warn early about expired links or wrong passcodes, show estimated remaining time for folder shares, and enable Reveal in Finder while downloading, with live speed and smoothed remaining time.
- Pick which files to download from Baidu Netdisk multi-file shares with Select All, Invert Selection, and Deselect All, live selected counts and size totals, and only the checked files transferred and downloaded, labelled as a partial download with the file count in the task name.
- Fixed occasional "failed to create transfer folder" errors when downloading only some files from a Baidu Netdisk share by pre-creating the folder and retrying automatically, with a clear message if it still fails.
- Fixed Baidu Netdisk single-file recovery failing when cloud listing checksums use obfuscated formats, and surfaced clearer failure details; single-file tasks now show the file-type icon, and failed rows lead to Settings when already authorized.
- Fixed Baidu Netdisk share links copied from the browser address bar with a trailing list fragment being falsely reported as a wrong passcode, and added a clearer message when a passcode is actually wrong.
- Fixed Baidu Netdisk authorization status getting stuck on Checking in Settings and cached the latest result.
- Xunlei Pan share links can now be downloaded directly through Shandian by clicking "Download with Shandian": the local Xunlei app handles the transfer in the background, completed files move back automatically, and it falls back to the browser when Xunlei is unavailable.
- Copying Xunlei Pan share links no longer triggers an interrupting popup, and manually pasting one shows a clear unsupported notice without launching the Xunlei app; fixed share links being misidentified as raw direct links with a random share ID.
- Updated the full browser extension: added a Download with Shandian button to Baidu Netdisk share toolbars and one-click share detection in the toolbar popup for Baidu, Quark, and Alipan shares; resource pages now list detected cloud shares, magnets, and direct links for one-click download.
- Completed the missing English translations for Hugging Face model-file hints in the browser extension so the English UI no longer falls back to Chinese.
- The browser extension filters out client-installer links in page headers and footers, labels Xunlei Pan entries as Open Page, shows a clear notice card on share pages, and covers Xunlei Pan personal drive pages.
- Upgraded extension interception so dynamic export downloads triggered by web app buttons are handed to Shandian; while a download is handed over the browser's own bubble and paused item are hidden, and browser download notices return once the handover finishes.
- Improved extension setup and update guidance with a clear three-step guide, Chrome vs. Edge Developer mode locations, and switchable Chrome/Edge animations for installing and pinning the extension; a welcome page appears after install, the bottom banner and sidebar Update Extension pill open the extensions page when a reload is needed, and installed state no longer reverts to Manual Install after long idle periods.
- Hidden the extension setup shortcut on the idle home view once connected, and routed clicks straight to the Browser Extension settings tab when not yet installed.
- Detect Bilibili live room links before downloading with a confirmation prompt, and show "Recording live stream · click × to stop" once recording starts; only concrete room URLs trigger confirmation, and the hover download button stays hidden on the live homepage.
- Split live recording controls into a stop button that finalizes and saves the recorded clip into Completed, and a close button that cancels and discards it, with a shortened active status that never truncates.
- Added two-layer smart naming for social media videos from X, Douyin, Xiaohongshu, and Weibo: cleans messy symbols and truncates cleanly in "Topic - Author" format, and uses the configured AI model when available to distill concise, safe filenames without overwriting existing files. Also removed trailing platform video ID suffixes from Bilibili, X, YouTube, and other downloads.
- Improved AI subtitle terminology extraction by scanning the full transcript for proper nouns, brands, and versioned names before translating.
- Improved video download reliability by automatically fetching missing media components when needed and falling back to native playable streams when no merger is available.
- Fixed downloads with unknown total size wrongly showing slow speed and a blank bar, now showing active progress, downloaded size, and a live indicator; fixed stray URL fragments briefly appearing in video thumbnails while metadata loads.
- Redesigned Settings for better clarity and responsiveness and fixed lag when opening Settings and switching tabs; simplified the Agent Tools tab to a compact single card with one-click instruction copy and clearer merge guidance, and added a component health check in Download settings.
- Improved PikPak reliability with a prominent authorization-expiry alert, automatic trash emptying and retry when storage is full, a one-click Empty Trash button, no solid gray thumbnails on partial videos, and hidden temporary handoff folders.
- Refined Trash and Completed views with file-type icons and subtle row dividers in Trash, hidden disabled Play/Pause All buttons on non-active tabs, and clear icons plus badges for missing files.
- Clicking a completion notification now opens the main window directly on the Completed tab and highlights the finished item.
- Polished onboarding and failure recovery with quick actions on the empty home view and direct fix buttons on failed tasks; the View File List context menu now appears only for completed items with a local folder and opens reliably from any view.
- The Feedback tab in About now offers only GitHub Issues and diagnostics export, with no email address shown.

## 0.22.55 · 2026-12-06

- Add Quark Pan and Alipan password-protected share link downloading: copying full share text automatically extracts the link and passcode, prompts for a passcode when missing, signs in through an embedded official web page on first use, and adds account management in Settings.
- Show a confirmation window before downloading Quark Pan / Alipan shares: inspect and check specific files with sizes, choose the save folder, automatically group multi-file shares into a named subfolder, and uncheck common promotional placeholder images by default.
- Upgrade Baidu Pan shares to a dedicated confirmation window with passcode input, custom save-location picker, and an auto-clean temporary transfer toggle; clipboard popups and banners now offer two direct choices, "Download with Shandian" and "Open in Baidu Pan".
- Add an opt-in "Auto-clean Quark temporary copy after download" checkbox to the Quark Pan share sheet, plus a confirmed one-click "Clean Temp Folder" button in both error cards and Settings to free up Quark drive space safely.
- Allow re-copying the same Baidu, Quark, or Alipan share link to trigger the clipboard popup again, and improve Alipan unavailable or forbidden share error messages.
- Refine the share download sheet: compact single-file layout, a clearer save-location card, and a calm error card with direct "Open Cloud Drive" and "Open Original Share" action buttons.
- Upgrade active downloads to native macOS selection: subtle row hover highlights, click to select, Shift-click range selection, Command-click toggling, and Select All with batch pause, resume, and remove actions.
- Unify multi-select bars across Active and Completed views, with batch removal confirmation that remembers the "Also move downloaded files to Trash" option.
- Improve failed task error messages: wrap cleanly on a dedicated line in a calmer muted coral tone; fix misaligned thumbnails on failed rows and half-black thumbnails on images still downloading.
- Refine the bottom clipboard banner with translucent frosted glass, clear Quark/Alipan share titles instead of raw IDs, an explicit close button, and bottom scroll padding so it never blocks the last row.
- Upgrade local speech transcription with title-guided vocabulary prompting and a new high-accuracy Turbo model preset, plus AI subtitle translation with whole-video glossary sampling, bidirectional context, and a lightweight reflection review pass.
- Fix 3–5 second subtitle timestamp drift in local speech transcription by aligning every cue to actual spoken timing and splitting long pauses automatically; also drop phantom words after trailing silence and stop moving punctuated sentence-ending words onto the next line.
- Redesign the local speech model selector in Settings into a clean vertical card list with larger typography, clearer tier names (Lite / Balanced / Flagship Recommended), and green active indicators.
- Keep active downloads focused on network transfers: completed videos move straight to Completed, while speech transcription, AI subtitle translation, and "Export Video with Subtitles" all show live in-place progress on the original completed card.
- Add "Burn Hard Subtitles (MP4)" and "Export Video with Subtitles": export from the context menu as a live task with progress, post a dedicated "Subtitled Video Exported" notification, and hide the translate action on already translated videos.
- Stop embedding unstyled subtitle tracks into translated MP4s so players like IINA select the styled bilingual subtitle first, and increase the default bilingual subtitle font size for windowed and full-screen playback.
- Improve duplicate-download handling: allow re-downloading automatically when the original file is missing, and offer a direct "Download Again" action when the file still exists.
- Clear download speed immediately and switch the top banner to processing status when videos enter merging, speech transcription, or subtitle translation, and show live percentage with steady forward progress during local transcription.

## 0.22.32 · 2026-12-04

- Streamlined WeChat Channels downloads: copy a link or paste it into New Download to parse and download silently without opening or switching browsers, using a guest session when available or a one-time in-app Tencent Yuanbao sign-in.
- WeChat Channels tasks now display the cover thumbnail, resolved title, live progress bar, and transfer speed as soon as download starts, and hide random share codes from the clipboard popup.
- Improved X link detection and display: profiles and posts without video no longer trigger download popups, while video posts show the author and post summary instead of a raw numeric ID.
- Sped up subtitle availability checks by skipping platforms without subtitle tracks immediately, using a lightweight check for YouTube, and prefetching in the background.
- Fixed inflated total sizes during segmented video downloads so actual file sizes are displayed accurately after merging.
- Improved Baidu Netdisk share downloads: retries skip already verified files and completed tasks accurately report cloud copy cleanup status.
- Updated the full browser extension to 1.12.9: automatic website downloads stay in the browser to avoid unwanted interception, alongside WeChat Channels support.
- Refined in-app release notes into concise, user-facing summaries.

## 0.22.20 · 2026-12-01

- Add Facebook and Instagram video and Reels download support.
- Improve MP4 compatibility for YouTube and other video sites so downloads show Finder thumbnails and play directly in QuickTime.
- Improve WeChat Channels downloads with automatic title extraction and window activation.
- Upgrade AI bilingual subtitles and local speech transcription: any completed video can be translated from its context menu, automatically transcribing audio when no subtitle track is available.
- Add one-click setup for local speech transcription tools and models in Settings, with background downloads, pause and resume, instant model switching, and Show in Finder.
- Improve subtitle sentence splitting, music-segment hallucination filtering, and translation alignment; embed clean default Chinese subtitles for QuickTime alongside comfortable bilingual subtitle styling, and remove the redundant subtitle structure menu item.
- Lower or disable reasoning effort across supported AI subtitle providers for faster translation, and verify the selected model directly during Test Connection.
- Refresh file-type thumbnail cards for installers, archives, audio, folders, and documents, with real thumbnails for local images.
- Fix completed items occasionally showing two highlighted rows at once, and display known file sizes in the New Task window.
- Automatically refresh expired Baidu Netdisk single-file links in the background while keeping downloaded segments.
- Update the browser extension to 1.12.6 with safer pause-first download takeover, Hugging Face repository folder-tree batch selection, and cleaner VJshi and Pixabay video detection.

## 0.22.8 · 2026-11-27

- Upgrade the Gopeed engine with adaptive multi-connection HTTP boost and BT cleanup stability fixes.
- Add two-round mirror racing and automatic resume failover for public GitHub and Hugging Face file links.
- Update the full Chrome / Edge extension to 1.12.1 with one-click download buttons on Aliyun Drive, Quark Drive and UC Drive.
- Add ⌘ / Shift multi-select with batch actions for completed items, plus a file drawer for folder and multi-file tasks.
- Add automatic YouTube rolling-subtitle cleanup (with `.original.bak` backup) and optional AI subtitle translation via local Ollama or OpenAI-compatible APIs.
- Update YouTube player extraction and recognize creator-provided captions. Subtitle failures now leave the video intact and show a separate status.
- Choose original captions or AI translation into Chinese per video job. Subtitle processing is also available from the completed item’s context menu and shows service errors.
- Add GitHub API rate-limit backoff and `releases.atom` fallback for update checks.
- Refresh the idle download page with browser-extension guidance and a list of common sources that adapts to the window width.
- Fix published notes being duplicated as development notes when both builds have the same version number.
- Use the current system proxy for YouTube and refresh media addresses after a temporary connection failure or HTTP 403. AI subtitle tasks show progress and explain local processing time or possible API charges. Subtitle cleanup removes leading speaker-change markers from YouTube captions.

## 0.22.6 · 2026-11-23

- Scan Feishu Docs and Wiki pages for original audio and video attachments. The list shows filenames, file sizes and selection count. Save one attachment directly or save several together in one folder. Feishu’s official lark-cli and authorization are required.
- Scan Qingque Docs for accessible original audio and video attachments, including items outside the visible area. Bulk media downloads from Qingque and other sites keep original filenames in one folder.
- Baidu Netdisk cleans up the current cloud transfer after the local download is verified. The transfer directory is available under My Application Data → bdpan → Shandian for manual cleanup.
- The home screen lists Baidu Netdisk, Feishu Docs and Qingque Docs. The full Chrome / Edge extension is now 1.11.39. Reload it on your browser’s extensions page after upgrading.

## 0.22.2 · 2026-11-23

- Package original audio and video from Feishu documents in one ZIP. Choose Pack Feishu Document Media in the full Chrome or Edge extension, or paste a Feishu document link into Shandian. Install the official Feishu lark-cli and authorize an account with download access first. Shandian validates downloaded file sizes and reports permission failures.
- Press Esc or use the Exit Full Screen toolbar button in the main window to restore the window and its standard controls.
- The bundled full browser extension is now version 1.11.35. Reload it once on your browser's extensions page after upgrading.

## 0.22.1 · 2026-11-23

- Scan a web page for downloadable links and add selected files together. Select downloadable audio and video to save them in one ZIP. The app shows the completed file count, download speed, and archive creation status. Retrying can reuse downloaded files that passed validation.
- Paste a Baidu Netdisk share URL and access code to download in Shandian. Install and authorize Baidu's official bdpan tool once, then save files locally without the Baidu Netdisk desktop app. Shandian shows transferred bytes, speed, and percentage when the total size is available. You can also open the official share page, and the app explains common share errors. Baidu Netdisk controls transfer permissions and speed.
- Download audio and video from documents individually or as a ZIP. For example, in Qingque Docs the full Chrome or Edge extension lists accessible original media attachments, including items outside the visible area. On Feishu Docs and similar sites, the general web tools can find accessible direct links and media exposed to your account.
- The bundled full browser extension is now version 1.11.34. Reload it once on your browser's extensions page after upgrading.

## 0.21.2 · 2026-11-22

- The browser extension now supports “Detect Media on This Page”: captures common audio and video formats automatically, shows a live badge count on the toolbar icon, and adapts the main action to audio or video.
- Added inline audio preview with a waveform and progress bar: click to preview in the current tab's context (preserving referrer and sign-in state), with live time display and click-to-seek along the waveform.
- Automatic media naming: detects the item's title from the active card on the page, skips opaque hash filenames and UI labels, and saves downloads with readable names.
- Multi-select ZIP download: selecting multiple audio or video items packs them into a single `.zip` archive via the desktop app instead of opening multiple confirmation dialogs; stopping detection with captured items now asks for confirmation with Cancel / Clear.
- Starting a download brings the main Shandian window to the front on the Active downloads view so progress is immediately visible.
- The browser extension has been updated to `1.11.32`. Click Reload for it once on the browser's extensions page.

## 0.20.6 · 2026-11-15

- When a download makes no progress for a while, Thunder is now the first option: it connects directly, uses no proxy traffic and no daily cloud quota, and PikPak becomes the fallback.
- PikPak hand-offs disclose the cost first: before handing a task over, the app states that fetching it back goes through the system proxy, roughly how much traffic that takes, and offers "Download via cloud (uses proxy traffic)", "Hand to Thunder" and "Keep waiting". Each task is asked once; several stalled tasks are merged into a single prompt. Manual hand-offs ask the same way once, with an option to stop asking.
- Handing a task to Thunder no longer raises repeated system permission requests: Accessibility is checked silently, and when it is missing a single notice explains it with an "Open System Settings" button. Settings › General shows the current state with a direct way to grant it.
- New tasks start in the last used save location: magnet and torrent files, video sites and other files are tracked separately. The location menu offers "Remember this location", and Settings › Downloads turns this on or off.
- Task state stays in sync with Thunder: tasks deleted in Thunder, or cancelled in its new-task window, are detected automatically and marked "Deleted in Thunder" or "Not handed to Thunder" instead of staying on "Check Thunder". Hand them over again from the notice, the row button or the context menu, keeping progress and save location.
- Fewer notices: none appear after a successful hand-off, and when confirmation in Thunder is required the app shows a single line and reveals that task.
- Fewer requests for the Downloads folder: it is read only when needed, and declining access is not asked again. The system dialog now explains why access is needed.
- The download engine and the video parser are signed with the app's own certificate, so the system treats them as part of the app and permissions already granted carry over to new versions.

## 0.20.1 · 2026-11-06

- Clicking a torrent file on a web page now hands it straight to Shandian Download Manager.
- On Douyin, Xiaohongshu, Bilibili, YouTube and other video sites, a Download button appears in the top-right corner when you point at a video.
- Settings › General now lets you make Shandian Download Manager the default app for magnet links and torrent files. It asks once on first use.
- The browser extension takes over downloads from web pages: files of 5 MB and above, and torrent files. The extension is also on the Chrome Web Store and Edge Add-ons, and the store version takes over downloads and sends torrent links in the same way.

## 0.19.11 · 2026-11-06

- Fixed a flood of “New Download” windows that could appear when opening the browser. The extension no longer takes over downloads that other extensions start in the background, takes over the same link only once within a short time, and the app no longer opens a second window for a link that is already waiting for confirmation.
- Fixed “Open Shandian at Login” possibly failing to start in release builds. The login item is removed when the app is uninstalled.
- The extension icon in the browser toolbar is larger, matching other extensions.
- The browser extension has been updated. Click Reload for it once on the browser's extensions page.

## 0.19.7 · 2026-11-05

- Fixed tasks taken back from Thunder staying on “Check Thunder” and never being retrieved.
- Fixed “Failed to get torrent file” when handing a task back to Thunder: the folder now returns to where Thunder expects it, and its original task continues.
- If Thunder says the task already exists, the hand-off is undone, Shandian keeps downloading, and it explains that the old task must be permanently deleted in Thunder, including from its trash.
- Stuck tasks now go to Thunder automatically when PikPak isn't linked or can't be reached. This is on by default and can be turned off in Settings.
- A task that is paused in Thunder after hand-off now starts automatically. Other paused tasks in Thunder start too.
- Clear messages when PikPak, GitHub or a site can't be reached and a VPN or proxy may be needed.
- Guidance when Accessibility permission is missing, plus a permission status in Settings.
- Notices moved to the bottom of the window so they no longer cover the download speed. The list no longer flickers during Take Back.
- Release builds now use a fixed signature, so Accessibility permission survives future updates. Updating from an older version requires allowing it once more.

## 0.19.0 · 2026-11-05

- When a task is stuck, Shandian explains the PikPak and Thunder routes. After you sign in to PikPak, the task moves over automatically, and a local counter shows how many tasks were rescued.
- Thunder and PikPak now act only as relays: finished files return to the original location, and relay folders and cloud copies are cleaned up automatically. Retrieval from Thunder shows its progress in stages.
- Pause All and Resume All also control tasks in Thunder. If Thunder isn't open, Shandian says so, and tasks continue once it opens.
- New scheduled downloads: download only during chosen hours, with automatic pause and resume.
- New language setting: Same as System, Simplified Chinese or English. The browser extension also supports English and follows the browser's language.
- New MCP server for AI tools to add downloads, check progress, pause and resume. Works with Claude Code, Codex, ChatGPT, Cursor and more, and can't delete tasks or files.
- Diagnostics can be exported for feedback, without paths, titles, links or tokens.
- Settings reorganized: General comes first and opens by default, all pages are the same size, and Browser Extension and AI Tools have their own pages.
- Notices now float above the content so the list doesn't jump. Tooltips share one style and appear immediately.
- Fixed missing context menu items, play-while-downloading and automatic hand-off after retrieval. Fixed Settings and About needing two clicks when the window wasn't in front.
