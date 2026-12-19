import AppKit
import SwiftUI
@preconcurrency import UserNotifications

private struct UpdateMenuButton: View {
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        if case .waitingForTasks(let reason) = checker.phase {
            Button(reason == .update ? L("取消等待升级") : L("取消等待重启")) { checker.cancelWaiting() }
        } else {
            Button("检查更新…") { checker.checkFromMenu() }.disabled(checker.phase != .idle)
        }
    }
}

@main
struct IDMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store: DownloadStore

    init() {
        do {
            try LegacyMigration.prepareForLaunch()
        } catch {
            let alert = NSAlert()
            alert.messageText = L("IDM 暂时无法载入下载数据")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            exit(EXIT_FAILURE)
        }
        // 登录启动或后台接管时可以一直没有主窗口。任务库创建后就应参与退出确认和保存。
        let lifecycle = _delegate.wrappedValue
        _store = StateObject(wrappedValue: lifecycle.attach(DownloadStore()))
    }

    var body: some Scene {
        // 关窗后下载照常进行，从菜单栏「打开 IDM」恢复主窗口。
        Window(L("IDM"), id: "main") {
            MainView(store: store)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 960, height: 692)
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutMenuButton()
                UpdateMenuButton(checker: store.updates)
                Button("导出诊断信息…") { store.exportDiagnostics() }
            }
            CommandGroup(replacing: .newItem) {
                Button("新建下载…") { store.showNewSheet = true }.keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Button("粘贴并下载") {
                    if let s = NSPasteboard.general.string(forType: .string) { store.add(text: s) }
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandGroup(after: .appSettings) { BrowserMenuButton() }
        }

        Settings {
            SettingsView(store: store)
        }

        Window(L("浏览器扩展"), id: "browser") {
            BrowserSetupView(token: store.engineToken)
                // BrowserSetupView 自带滚动视图，窗口只需允许纵向调整。
                .frame(width: SettingsView.windowWidth)
                .frame(minHeight: 420, idealHeight: 640)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: SettingsView.windowWidth, height: 640)

        Window(L("登录 PikPak"), id: "pikpak-login") {
            PikPakLoginWindow()
        }
        .windowResizability(.contentSize)

        Window(L("关于 IDM"), id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuBarContent(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
    }
}

/// 「监听剪贴板」开关（菜单栏「IDM」和状态栏菜单里都有）
struct ClipboardToggle: View {
    @AppStorage(ClipboardWatcher.enabledKey) private var on = true
    var body: some View { Toggle("复制链接后弹出下载提示", isOn: $on) }
}

struct BrowserMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("浏览器扩展…") {
            DockVisibility.showInDock()
            openWindow(id: "browser")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private struct AboutMenuButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("关于 IDM") { AppInfo.showAbout(.intro, openWindow) }
        Button("更新记录") { AppInfo.showAbout(.changelog, openWindow) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private(set) weak var store: DownloadStore?

    @MainActor func attach(_ store: DownloadStore) -> DownloadStore {
        self.store = store
        return store
    }

    @MainActor private lazy var dockVisibility = DockVisibility()
    private var keyMonitor: Any?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // 菜单、快捷键、程序坞和系统退出请求共用同一个判断。空闲时也明确答复脚本的退出请求。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        QuitCoordinator.shouldTerminate(store: store)
    }

    @MainActor
    @discardableResult
    static func exitMainFullScreen(_ window: NSWindow?, isRepeat: Bool = false) -> Bool {
        guard let window, window.identifier?.rawValue == "main", window.styleMask.contains(.fullScreen),
              window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        if !isRepeat { window.toggleFullScreen(nil) }
        return true
    }

    /// 窗口里任何地方按 ⌘V 都能下载；焦点在输入框（搜索、新建下载）时照常粘贴文字
    func applicationDidFinishLaunching(_ notification: Notification) {
        dockVisibility.start()
        LoginLaunch.migrate()
        if let credentials = SubtitleCredentialStore.live {
            Task { @MainActor in
                let restored = await Task.detached { credentials.restoreAtLaunch() }.value
                let current = credentials.load()
                if restored || current.storageWarning { current.notifyCredentialChange() }
            }
        }
        // 主窗口先出来，再问一次默认打开方式
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { DefaultHandler.askOnce() }
        UNUserNotificationCenter.current().delegate = self
        DownloadStore.registerNotificationActions()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock).isEmpty,
               MainActor.assumeIsolated({ Self.exitMainFullScreen(event.window ?? NSApp.keyWindow, isRepeat: event.isARepeat) }) {
                return nil
            }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "v",
                  !(event.window?.firstResponder is NSTextView),
                  event.window?.sheets.isEmpty ?? true,
                  let text = NSPasteboard.general.string(forType: .string) else { return event }
            MainActor.assumeIsolated { self?.store?.add(text: text) }
            return nil
        }
    }

    /// 完成通知：点「打开」打开文件，「在访达中显示」定位文件，点通知本身打开主窗口并跳到「已完成」
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let path = info["path"] as? String
        let itemID = info["itemID"] as? String
        let action = response.actionIdentifier
        let targetStore = store
        await MainActor.run {
            switch action {
            case "open":
                guard let path, FileManager.default.fileExists(atPath: path) else {
                    targetStore?.openCompletedFromNotification(itemID: itemID, path: path)
                    return
                }
                CompletedFileAction.perform(URL(fileURLWithPath: path))
            case "reveal":
                guard let path, FileManager.default.fileExists(atPath: path) else {
                    targetStore?.openCompletedFromNotification(itemID: itemID, path: path)
                    return
                }
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            default:
                targetStore?.openCompletedFromNotification(itemID: itemID, path: path)
            }
        }
    }

    /// App 在前台时也显示通知
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func applicationWillTerminate(_ notification: Notification) {
        dockVisibility.stop()
        MainActor.assumeIsolated { store?.shutdown() }
    }

    nonisolated static func isApplicationURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "idm" || scheme == "shandian"
    }

    /// 磁力链接、.torrent 文件用本 App 打开时走这里；
    /// 另有 idm://add?url=<链接>（可多个 url，加 confirm=0 不弹确认框），给脚本、skill、书签用：`open -g "idm://add?url=…"` 不抢焦点
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for u in urls {
                if Self.isApplicationURL(u) {
                    let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    let links = items.filter { $0.name == "url" }.compactMap(\.value)
                    // confirm=0：脚本 / skill 批量投递，不弹确认框，按默认规则直接下
                    if items.contains(where: { $0.name == "confirm" && $0.value == "0" }) {
                        store?.startWithoutAsking(links)
                    } else {
                        store?.request(links)
                    }
                } else {
                    store?.add(link: u.isFileURL ? u.path : u.absoluteString)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var store: DownloadStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let text = MenuBarSpeed.labelText(for: store.items, totalSpeed: store.totalSpeed,
                                          standalone: store.unlistedProcessing.values.first)
        Image(nsImage: MenuBarSpeed.statusImage(speedText: text))
            .accessibilityLabel(text.map { "IDM \($0)" } ?? "IDM")
            .onAppear { store.openMainWindow = { openWindow(id: "main") } }
    }
}

struct MenuBarContent: View {
    @ObservedObject var store: DownloadStore
    var body: some View {
        let tasks = MenuBarMenu.tasks(store.items)
        let standalone = store.unlistedProcessing
        if tasks.isEmpty && standalone.isEmpty { Text(L("没有进行中的任务")) }
        ForEach(standalone.keys.sorted(), id: \.self) { path in
            if let processing = standalone[path] {
                let file = URL(fileURLWithPath: path)
                Button(MenuBarMenu.taskRow(title: file.lastPathComponent, tag: processing.menuStatus)) {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
            }
        }
        ForEach(tasks.prefix(6)) { item in
            Button(MenuBarMenu.title(for: item)) { store.focus(item.id) }
        }
        if tasks.count > 6 {
            Text(String(format: L("还有 %lld 项任务…"), Int64(tasks.count - 6)))
        }
        Divider()
        Button("打开 IDM") { store.showMainWindow() }
        Button(store.allPaused ? L("全部继续") : L("全部暂停")) { store.toggleAll() }.disabled(!store.canToggleAll)
        Divider()
        ClipboardToggle()
        BrowserMenuButton()
        Divider()
        Button("退出") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
