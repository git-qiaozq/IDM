import AppKit

@MainActor
enum QuitCoordinator {
    private static var relaunchScheduled = false
    private static var showingAlert = false

    // 更新已替换程序包或切换语言已安排重启时，不能再取消退出并留下等待重启的进程。
    static func terminateForRelaunch() {
        relaunchScheduled = true
        defer { relaunchScheduled = false }
        NSApp.terminate(nil)
    }

    static func activeCount(_ items: [Item], unlisted: Int = 0) -> Int {
        var count = unlisted
        var processingPaths = Set<String>()
        for item in items {
            if item.isManagedDownload {
                count += 1
            } else if item.localProcessing != nil {
                // 同一个本地文件可能对应多条历史记录。
                if let path = item.file?.path, !processingPaths.insert(path).inserted { continue }
                count += 1
            }
        }
        return count
    }

    static func shouldTerminate(store: DownloadStore?,
                                confirm: @MainActor (Int) -> NSApplication.ModalResponse = ask,
                                keepRunning: @MainActor () -> Void = hideAfterCancellation) -> NSApplication.TerminateReply {
        guard !relaunchScheduled, let store else { return .terminateNow }
        guard !showingAlert else { return .terminateCancel }
        let count = activeCount(store.items, unlisted: store.unlistedProcessing.count)
        guard count > 0 else { return .terminateNow }

        showingAlert = true
        defer { showingAlert = false }
        switch confirm(count) {
        case .alertFirstButtonReturn:
            keepRunning()
            return .terminateCancel
        case .alertSecondButtonReturn: return .terminateNow
        default: return .terminateCancel
        }
    }

    private static func hideAfterCancellation() {
        // 保留新建任务面板及尚未保存的设置。
        DispatchQueue.main.async { NSApp.hide(nil) }
    }

    private static func ask(_ count: Int) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = String(format: L("还有 %lld 个任务正在进行"), Int64(count))
        alert.informativeText = L("退出会中断下载、转写、翻译或导出。选择在后台继续运行，可以收起窗口并保留任务。")
        alert.addButton(withTitle: L("在后台继续运行"))
        alert.addButton(withTitle: L("仍然退出")).hasDestructiveAction = true
        alert.addButton(withTitle: L("取消")).keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }
}
