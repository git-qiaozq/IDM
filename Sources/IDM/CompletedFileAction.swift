import AppKit

/// 已完成任务的默认动作。列表、文件抽屉和系统通知走同一条路径。
enum CompletedFileAction {
    case openDefault
    case revealInFinder

    private static let archiveExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "tbz2",
        "xz", "txz", "zst", "lz", "lz4", "cab", "xip", "z", "bz", "lzma", "br", "cpio", "tbz", "tzst"
    ]

    private static let scriptOrExecutableExtensions: Set<String> = [
        "sh", "bash", "zsh", "command", "py", "rb", "pl", "php",
        "js", "mjs", "cjs", "jar", "scpt", "applescript", "workflow",
        "mobileconfig", "terminal", "action", "exe", "bat", "cmd", "msi", "ps1",
        "fish", "ksh", "csh", "tcsh", "pyw", "scptd", "swift", "wflow"
    ]

    static func mode(for url: URL?) -> Self {
        guard let url, url.isFileURL else { return .revealInFinder }
        let ext = url.pathExtension.lowercased()
        return archiveExtensions.contains(ext) || scriptOrExecutableExtensions.contains(ext)
            ? .revealInFinder : .openDefault
    }

    static func rowTooltip(for item: Item) -> String {
        if item.fileGone { return L("文件已不在原位置，可右键从列表移除") }
        return mode(for: item.file ?? item.location) == .revealInFinder
            ? L("双击在访达中显示（支持 ⌘ / Shift 多选）")
            : L("双击打开（支持 ⌘ / Shift 多选）")
    }

    /// 真正打开时再检查链接目标和没有后缀的可执行文件，避免滚动列表时逐个访问磁盘。
    static func resolvedMode(for file: URL) -> Self {
        guard mode(for: file) == .openDefault else { return .revealInFinder }
        let target = file.resolvingSymlinksInPath()
        if target.pathExtension.isEmpty,
           let props = try? target.resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey]),
           props.isRegularFile == true, props.isExecutable == true {
            return .revealInFinder
        }
        return mode(for: target)
    }

    struct IINALaunchPlan: Equatable, Sendable {
        let cli: URL
        let arguments: [String]
    }

    /// 当默认播放器为 IINA 且同目录存在与双语 `.zh-*.ass` 竞争的其他外挂字幕时，
    /// 优先通过 IINA 内置的 `iina-cli` 指定双语字幕轨，避免播放器按字母序选中纯外语原轨。
    static func preferredIINALaunch(
        for video: URL,
        defaultApp: URL?,
        preferredSubtitle: URL?,
        bundleIdentifier: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> IINALaunchPlan? {
        guard let defaultApp, let preferredSubtitle,
              FileSelection.videoExt.contains(video.pathExtension.lowercased()) else { return nil }
        guard bundleIdentifier(defaultApp)?.lowercased() == "com.colliderli.iina" else { return nil }
        let cli = defaultApp.appendingPathComponent("Contents/MacOS/iina-cli")
        guard isExecutable(cli.path) else { return nil }

        let videoStem = video.deletingPathExtension().lastPathComponent
        let subStem = preferredSubtitle.deletingPathExtension().lastPathComponent
        let prefix = videoStem.lowercased() + "."
        var slangTags: [String] = []
        if subStem.lowercased().hasPrefix(prefix) {
            let tag = String(subStem.dropFirst(videoStem.count + 1))
                .split(separator: ".").first.map(String.init) ?? ""
            if !tag.isEmpty { slangTags.append(tag.lowercased()) }
        }
        for fallback in ["zh", "zh-hans", "chi", "zho"] where !slangTags.contains(fallback) {
            slangTags.append(fallback)
        }
        let arguments = [
            "--no-stdin",
            "--mpv-sub-file=\(preferredSubtitle.path)",
            "--mpv-slang=\(slangTags.joined(separator: ","))",
            video.path
        ]
        return IINALaunchPlan(cli: cli, arguments: arguments)
    }

    @MainActor static func perform(_ file: URL) {
        guard file.isFileURL else { return }
        switch resolvedMode(for: file) {
        case .revealInFinder: NSWorkspace.shared.activateFileViewerSelecting([file])
        case .openDefault:
            guard FileSelection.videoExt.contains(file.pathExtension.lowercased()),
                  let app = NSWorkspace.shared.urlForApplication(toOpen: file),
                  Bundle(url: app)?.bundleIdentifier?.lowercased() == "com.colliderli.iina" else {
                NSWorkspace.shared.open(file)
                return
            }
            // 查找外挂字幕和等待启动器退出都不占用主线程。保留原来的默认打开路径作为兜底。
            Task.detached(priority: .userInitiated) {
                if let plan = preferredIINALaunch(for: file, defaultApp: app,
                                                  preferredSubtitle: SubtitlePolisher.preferredPlaybackSubtitle(for: file)) {
                    let process = Process()
                    process.executableURL = plan.cli
                    process.arguments = plan.arguments
                    process.standardInput = FileHandle.nullDevice
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    do {
                        try process.run()
                        process.waitUntilExit()
                        if process.terminationStatus == 0 { return }
                    } catch { /* 无法启动时沿用系统默认播放器。 */ }
                }
                await MainActor.run {
                    if resolvedMode(for: file) == .openDefault { NSWorkspace.shared.open(file) }
                    else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            }
        }
    }
}
