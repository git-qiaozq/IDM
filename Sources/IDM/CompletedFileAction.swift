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

    static func preferredIINALaunch(
        for video: URL,
        defaultApp: URL?,
        preferredSubtitle: URL?,
        bundleIdentifier: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> IINAPlayback? {
        guard let defaultApp, let preferredSubtitle,
              FileSelection.videoExt.contains(video.pathExtension.lowercased()) else { return nil }
        guard bundleIdentifier(defaultApp)?.lowercased() == "com.colliderli.iina" else { return nil }
        let cli = defaultApp.appendingPathComponent("Contents/MacOS/iina-cli")
        guard isExecutable(cli.path) else { return nil }

        guard video.isFileURL, preferredSubtitle.isFileURL,
              preferredSubtitle.pathExtension.lowercased() == "ass",
              preferredSubtitle.deletingLastPathComponent().standardizedFileURL == video.deletingLastPathComponent().standardizedFileURL,
              SubtitlePolisher.matchesSidecar(preferredSubtitle, video: video) else { return nil }
        return IINAPlayback(cli: cli, video: video.standardizedFileURL, subtitle: preferredSubtitle.standardizedFileURL)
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
            DispatchQueue.global(qos: .userInitiated).async {
                let subtitle = SubtitlePolisher.preferredPlaybackSubtitle(for: file)
                if let plan = preferredIINALaunch(for: file, defaultApp: app, preferredSubtitle: subtitle),
                   plan.launch() { return }
                DispatchQueue.main.async {
                    if resolvedMode(for: file) == .openDefault { NSWorkspace.shared.open(file) }
                    else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            }
        }
    }
}
