import AppKit
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI

/// 偏好设置里的开关（UserDefaults 键集中在这里）
enum Prefs {
    static let maxRunningKey = "maxRunning"
    static let preventSleepKey = "preventSleep"
    static let notifyKey = "notifyOnFinish"
    static let downloadLimitKey = "downloadLimit"   // KB/s，0 不限
    static let autoThunderKey = "autoThunder"
    static var autoThunder: Bool { UserDefaults.standard.object(forKey: autoThunderKey) as? Bool ?? true }   // 11-05 用户定：没关联云盘或云盘连不上时，下不动就自动交给迅雷（没装迅雷不会交）
    static let autoCloudKey = "autoCloud"
    static var autoCloud: Bool { UserDefaults.standard.object(forKey: autoCloudKey) as? Bool ?? true }   // 11-04 用户定：下不动就自动转，提示里写清用了几次
    static let autoCleanCloudKey = "autoCleanCloud"
    static var autoCleanCloud: Bool { UserDefaults.standard.object(forKey: autoCleanCloudKey) as? Bool ?? true }   // 免费空间小，拉回后默认清理才能循环用
    static let scheduleOnKey = "scheduleOn", scheduleFromKey = "scheduleFrom", scheduleToKey = "scheduleTo"
    static var scheduleOn: Bool { UserDefaults.standard.bool(forKey: scheduleOnKey) }
    static var scheduleFrom: Int { UserDefaults.standard.object(forKey: scheduleFromKey) as? Int ?? 1 }
    static var scheduleTo: Int { UserDefaults.standard.object(forKey: scheduleToKey) as? Int ?? 8 }
    static var downloadLimit: Int { UserDefaults.standard.integer(forKey: downloadLimitKey) }

    static var maxRunning: Int { let v = UserDefaults.standard.integer(forKey: maxRunningKey); return v > 0 ? v : 5 }
    static var preventSleep: Bool { UserDefaults.standard.object(forKey: preventSleepKey) as? Bool ?? true }
    static var notify: Bool { UserDefaults.standard.object(forKey: notifyKey) as? Bool ?? true }
    static let doneSoundKey = "doneSound"
    static var doneSound: Bool { UserDefaults.standard.object(forKey: doneSoundKey) as? Bool ?? true }

    /// 记住上次的保存位置（11-15 用户定）：开着时新建任务直接从上次存的地方开始，不用每次点。
    /// 磁力/种子、视频网站、其他各记一份，免得拿电影的位置去存网页上的小文件
    static let rememberDirKey = "rememberLastDir"
    static var rememberDir: Bool { UserDefaults.standard.object(forKey: rememberDirKey) as? Bool ?? true }
    static func lastDirKey(_ kind: LinkKind?) -> String {
        switch kind {
        case .magnet, .torrentFile, .ed2k: "lastDir.movie"
        case .videoSite: "lastDir.video"
        default: "lastDir.other"
        }
    }
    static func lastDir(_ kind: LinkKind?) -> URL? {
        guard rememberDir, let path = UserDefaults.standard.string(forKey: lastDirKey(kind)),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
    static func setLastDir(_ url: URL, kind: LinkKind?) {
        UserDefaults.standard.set(url.path, forKey: lastDirKey(kind))
    }
}

/// 有任务在下时不让 Mac 因闲置睡眠（合盖、手动睡眠照常）；没在下就放开
@MainActor
final class SleepGuard {
    private var assertion: IOPMAssertionID = 0
    private var held = false

    func update(downloading: Bool) {
        let want = downloading && Prefs.preventSleep
        if want, !held {
            held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "IDM 正在下载" as CFString, &assertion) == kIOReturnSuccess
        } else if !want, held {
            IOPMAssertionRelease(assertion)
            held = false
        }
    }
}

enum SettingsTab { case general, download, subtitles, drives, browser, ai, advanced }

@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var requestedTab: SettingsTab?
    var opener: (() -> Void)?

    func open(_ tab: SettingsTab) {
        requestedTab = tab
        NSApp.activate(ignoringOtherApps: true)
        if let opener {
            opener()
        } else if !NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }
}

private struct IDMPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.tint.opacity(configuration.isPressed ? 0.85 : hovered ? 0.92 : 1.0))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onHover { hovered = $0 }
    }
}

private struct IDMSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(configuration.isPressed ? Theme.faint.opacity(1.8) : hovered ? Theme.faint.opacity(1.4) : Theme.raised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(hovered ? Color.primary.opacity(0.24) : Color.primary.opacity(0.14), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onHover { hovered = $0 }
    }
}

private struct IDMDangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.failed)
            .padding(.horizontal, 12)
            .frame(height: 29)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(configuration.isPressed ? Theme.failed.opacity(0.18) : hovered ? Theme.failed.opacity(0.11) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Theme.failed.opacity(hovered ? 0.7 : 0.35), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onHover { hovered = $0 }
    }
}

struct SettingsView: View {
    static let windowWidth: CGFloat = 560

    let store: DownloadStore
    @AppStorage(Prefs.maxRunningKey) private var maxRunning = 5
    @AppStorage(Prefs.preventSleepKey) private var preventSleep = true
    @AppStorage(Prefs.notifyKey) private var notify = true
    @AppStorage(Prefs.doneSoundKey) private var doneSound = true
    @AppStorage(Prefs.downloadLimitKey) private var limit = 0
    @State private var baiduStatus: BaiduDownloads.AccountStatus? = BaiduDownloads.cachedAccountStatus
    @State private var checkingBaidu = false
    @State private var cleaningBaiduTemp = false
    @State private var loggingOutBaidu = false
    @State private var installingRuntime = false
    @State private var runtimeNote: String?
    @State private var hasYtDlp = YtDlp.isAvailable
    @State private var hasFFmpeg = MediaRuntime.ffmpegPath != nil
    @State private var hasJSRuntime = MediaRuntime.jsRuntimeArgument != nil
    @AppStorage(Prefs.scheduleOnKey) private var scheduleOn = false
    @AppStorage(Prefs.scheduleFromKey) private var scheduleFrom = 1
    @AppStorage(Prefs.scheduleToKey) private var scheduleTo = 8
    @ObservedObject private var cloudPan = CloudPanManager.shared
    @AppStorage(ClipboardWatcher.enabledKey) private var watchClipboard = true
    @AppStorage(NewTaskPanels.askKey) private var confirmNew = true
    @AppStorage(Prefs.rememberDirKey) private var rememberDir = true
    @State private var launchAtLogin = LoginLaunch.isEnabled
    @State private var ownsLinks = DefaultHandler.isDefault
    @State private var tab = SettingsTab.general
    @ObservedObject private var settingsNav = SettingsNavigation.shared
    @State private var language = AppLanguage.current
    @State private var aiCopied: String?
    @State private var dirsVersion = 0   // 改了位置后刷新显示

    var body: some View {
        TabView(selection: $tab) {
            Form {
            Section("启动与系统") {
                Toggle("登录时自动打开 IDM", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { try LoginLaunch.set(on) }
                        catch { launchAtLogin = LoginLaunch.isEnabled }
                    }
                SettingsToggle("下载时不让 Mac 进入睡眠", isOn: $preventSleep,
                               help: "只阻止闲置睡眠；合上盖子或手动睡眠照常")
                LabeledContent("磁力链接和种子文件") {
                    if ownsLinks {
                        Text("用 IDM 打开").foregroundStyle(.secondary)
                    } else {
                        Button("设为默认") { Task { await DefaultHandler.makeDefault(); ownsLinks = DefaultHandler.isDefault } }
                            .buttonStyle(IDMSecondaryButtonStyle())
                    }
                }
                .onAppear { ownsLinks = DefaultHandler.isDefault }
            }

            Section("完成提醒") {
                Toggle("下载完成时通知", isOn: $notify)
                Toggle("下载完成时播放提示音", isOn: $doneSound)
            }

            Section("应用") {
                Picker("语言", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text(verbatim: $0.label).tag($0) }
                }
                .onChange(of: language) { _, new in new.save(); AppLanguage.askToReopen() }
                UpdateToggle(checker: store.updates)
            }
            }
            .formStyle(.grouped)
            .tabItem { Label("通用", systemImage: "gearshape") }
            .tag(SettingsTab.general)

            Form {
            Section("下载") {
                Picker("同时下载", selection: $maxRunning) {
                    ForEach([1, 2, 3, 5, 8, 10], id: \.self) { Text("\($0) 个任务").tag($0) }
                }
                .onChange(of: maxRunning) { store.reapplyEngineSettings() }
                Picker("下载限速", selection: $limit) {
                    Text("不限速").tag(0)
                    ForEach([512, 1024, 2048, 5120, 10240], id: \.self) { kb in
                        Text(kb < 1024 ? "\(kb) KB/s" : "\(kb / 1024) MB/s").tag(kb)
                    }
                }
                .onChange(of: limit) { store.reapplyEngineSettings() }
                Toggle("新建任务时显示确认框", isOn: $confirmNew)
                SettingsToggle("复制链接后弹出下载提示", isOn: $watchClipboard,
                               help: "仅提示磁力、视频页面和常见文件链接；不会自动开始下载。关闭后仍可手动粘贴。")
                    .onChange(of: watchClipboard) { if !watchClipboard { store.clipboardLinks = nil } }
            }

            Section("保存位置") {
                dirRow(L("磁力、种子"), key: "dir.movie", current: Folders.movies)
                dirRow(L("视频网站"), key: "dir.video", current: Folders.videos)
                dirRow(L("其他文件"), key: "dir.other", current: Folders.others)
                SettingsToggle("记住上次的保存位置", isOn: $rememberDir,
                               help: "打开后，新建任务直接从上次存的文件夹开始，不用每次去挑。磁力/种子、视频网站、其他文件各记一份。关掉则每次回到上面设置的默认位置。")
            }
            .id(dirsVersion)

            Section("定时下载") {
                SettingsToggle("只在指定时段下载", isOn: $scheduleOn,
                               help: "请保持 IDM 运行。时段外自动暂停，到点自动继续。手动继续的任务不会再次暂停。此设置仅适用于本机下载内核的任务。")
                    .onChange(of: scheduleOn) { store.applyDownloadSchedule() }
                if scheduleOn {
                    Picker("开始时间", selection: $scheduleFrom) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    .onChange(of: scheduleFrom) { store.applyDownloadSchedule() }
                    Picker("结束时间", selection: $scheduleTo) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    .onChange(of: scheduleTo) { store.applyDownloadSchedule() }
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        componentPill("yt-dlp", ready: hasYtDlp)
                        componentPill("FFmpeg", ready: hasFFmpeg)
                        componentPill("Deno / Node", ready: hasJSRuntime)
                        Spacer()
                        if !hasFFmpeg || !hasJSRuntime {
                            HStack(spacing: 6) {
                                if installingRuntime {
                                    ProgressView().controlSize(.small)
                                }
                                Button(installingRuntime ? L("正在补齐…") : L("一键补齐组件")) {
                                    installingRuntime = true
                                    runtimeNote = L("正在自动下载并校验组件，请稍候…")
                                    Task {
                                        let res = await MediaRuntime.ensureAll()
                                        await MainActor.run {
                                            installingRuntime = false
                                            hasYtDlp = YtDlp.isAvailable
                                            hasFFmpeg = MediaRuntime.ffmpegPath != nil
                                            hasJSRuntime = MediaRuntime.jsRuntimeArgument != nil
                                            runtimeNote = (res.ffmpeg && res.js)
                                                ? L("已补齐 FFmpeg 与 JS 解析组件，现在可直接下载高清视频与音频。")
                                                : L("部分组件拉取失败，请检查网络连接（境外组件可能需要代理）后点击重试。")
                                        }
                                    }
                                }
                                .buttonStyle(IDMPrimaryButtonStyle())
                                .disabled(installingRuntime)
                            }
                        }
                    }
                    if let runtimeNote {
                        Text(runtimeNote)
                            .font(.system(size: 12))
                            .foregroundStyle((hasFFmpeg && hasJSRuntime) ? Color(nsColor: .systemGreen) : Theme.failed)
                    }
                }
                .onAppear {
                    hasYtDlp = YtDlp.isAvailable
                    hasFFmpeg = MediaRuntime.ffmpegPath != nil
                    hasJSRuntime = MediaRuntime.jsRuntimeArgument != nil
                }
            } header: {
                HStack(spacing: 4) {
                    Text("视频解析与合并组件").font(.system(size: 13.5, weight: .semibold))
                    SettingsHelp("下载 YouTube 等网站的高清视频合并与音频提取需要 FFmpeg 和 Deno。缺失时会自动补齐，也可点击这里手动安装。")
                }
            }
            }
            .formStyle(.grouped)
            .tabItem { Label("下载", systemImage: "arrow.down.circle") }
            .tag(SettingsTab.download)

            Form {
                SubtitleSettingsSection()
            }
            .formStyle(.grouped)
            .tabItem { Label("视频字幕", systemImage: "captions.bubble") }
            .tag(SettingsTab.subtitles)

            Form {

            Section {

                // 1. 百度网盘
                driveRow {
                    providerBadge("度", color: Color(red: 0.0, green: 0.53, blue: 0.91))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("百度网盘").font(.system(size: 13.5, weight: .semibold))
                        if let st = baiduStatus {
                            let dotColor = st.authorized
                                ? Color(nsColor: .systemGreen)
                                : (st.needsLogin ? Theme.sub.opacity(0.5) : Theme.failed)
                            let textColor = st.authorized
                                ? Color(nsColor: .systemGreen)
                                : (st.needsLogin ? Theme.sub : Theme.failed)
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(dotColor)
                                    .frame(width: 7, height: 7)
                                Text(st.version.map { "\($0) · \(st.message)" } ?? st.message)
                                    .font(.system(size: 12))
                                    .foregroundStyle(textColor)
                                    .lineLimit(1)
                            }
                        } else if BaiduDownloads.executable != nil {
                            Text(checkingBaidu ? L("正在检查授权状态…") : L("已安装 bdpan"))
                                .font(.system(size: 12)).foregroundStyle(Theme.sub)
                        } else {
                            HStack(spacing: 6) {
                                Circle().fill(Theme.sub.opacity(0.5)).frame(width: 7, height: 7)
                                Text("未安装 bdpan 工具").font(.system(size: 12)).foregroundStyle(Theme.sub)
                            }
                        }
                    }
                } actions: {
                    if let exe = BaiduDownloads.executable {
                        if baiduStatus?.authorized == true {
                            Button(cleaningBaiduTemp ? L("清理中…") : L("清理临时转存")) {
                                let alert = NSAlert()
                                alert.messageText = L("清理百度网盘临时转存？")
                                alert.informativeText = L("仅删除百度网盘「我的应用数据 → bdpan → Shandian」里的临时转存文件，不动网盘其他内容。")
                                alert.addButton(withTitle: L("确认清理"))
                                alert.addButton(withTitle: L("取消"))
                                guard alert.runModal() == .alertFirstButtonReturn else { return }
                                cleaningBaiduTemp = true
                                Task {
                                    let res = await BaiduDownloads.cleanAllShandianTemp(executable: exe)
                                    await MainActor.run {
                                        cleaningBaiduTemp = false
                                        store.notice = res.message
                                    }
                                }
                            }
                            .buttonStyle(IDMSecondaryButtonStyle())
                            .disabled(cleaningBaiduTemp)

                            Button("重新登录") {
                                BaiduLoginWindow.present(forceReauth: true) { ok in
                                    if ok { refreshBaiduStatus() }
                                }
                            }
                            .buttonStyle(IDMSecondaryButtonStyle())

                            Button(loggingOutBaidu ? L("退出中…") : L("退出")) {
                                loggingOutBaidu = true
                                Task {
                                    _ = await BaiduDownloads.logout(executable: exe)
                                    await MainActor.run {
                                        loggingOutBaidu = false
                                        baiduStatus = BaiduDownloads.cachedAccountStatus
                                        store.notice = L("已退出百度网盘账号")
                                    }
                                }
                            }
                            .buttonStyle(IDMDangerButtonStyle())
                            .disabled(loggingOutBaidu)
                        } else {
                            Button(checkingBaidu ? L("检查中…") : L("刷新状态")) { refreshBaiduStatus() }
                                .buttonStyle(IDMSecondaryButtonStyle())
                                .disabled(checkingBaidu)

                            Button(baiduStatus?.needsUpgrade == true ? L("升级并登录") : L("登录账号")) {
                                BaiduLoginWindow.present { ok in
                                    if ok { refreshBaiduStatus() }
                                }
                            }
                            .buttonStyle(IDMPrimaryButtonStyle())
                        }
                    } else {
                        Button("安装并登录") {
                            BaiduLoginWindow.present { ok in
                                if ok { refreshBaiduStatus() }
                            }
                        }
                        .buttonStyle(IDMPrimaryButtonStyle())
                    }
                }

                // 2. 阿里云盘  3. 夸克网盘（严格按 百度 → 阿里 → 夸克 顺序）
                ForEach([CloudPanProvider.alipan, CloudPanProvider.quark], id: \.rawValue) { provider in
                    driveRow {
                        providerBadge(provider == .alipan ? "阿" : "夸",
                                      color: provider == .alipan ? Color(red: 0.40, green: 0.31, blue: 0.96) : Theme.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(provider.displayName).font(.system(size: 13.5, weight: .semibold))
                            if let label = cloudPan.accountLabel(provider) {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(nsColor: .systemGreen)).frame(width: 7, height: 7)
                                    Text(String(format: L("已关联：%@"), label))
                                        .font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemGreen))
                                }
                            } else {
                                HStack(spacing: 6) {
                                    Circle().fill(Theme.sub.opacity(0.5)).frame(width: 7, height: 7)
                                    Text("未登录").font(.system(size: 12)).foregroundStyle(Theme.sub)
                                }
                            }
                        }
                    } actions: {
                        if cloudPan.isLoggedIn(provider) {
                            if provider == .quark {
                                Button("清理临时转存") {
                                    let alert = NSAlert()
                                    alert.messageText = L("清理夸克临时转存？")
                                    alert.informativeText = L("仅删除夸克网盘「Shandian_Temp」文件夹里的临时文件，不动其他内容。")
                                    alert.addButton(withTitle: L("确认清理"))
                                    alert.addButton(withTitle: L("取消"))
                                    guard alert.runModal() == .alertFirstButtonReturn else { return }
                                    Task {
                                        if let count = try? await CloudPanManager.shared.clearAllQuarkTemp() {
                                            store.notice = count > 0
                                                ? String(format: L("已清理 %d 个夸克临时转存文件"), count)
                                                : L("夸克临时目录「Shandian_Temp」已是空的")
                                        }
                                    }
                                }
                                .buttonStyle(IDMSecondaryButtonStyle())
                            }
                            Button("重新登录") { CloudPanLoginWindow.present(provider: provider) { _ in } }
                                .buttonStyle(IDMSecondaryButtonStyle())
                            Button("退出") { cloudPan.logout(provider) }
                                .buttonStyle(IDMDangerButtonStyle())
                        } else {
                            Button("登录账号") { CloudPanLoginWindow.present(provider: provider) { _ in } }
                                .buttonStyle(IDMPrimaryButtonStyle())
                        }
                    }
                }
            } header: {
                HStack(spacing: 4) {
                    Text("网盘直接下载").font(.system(size: 13.5, weight: .semibold))
                    SettingsHelp("复制带提取码的分享文案即可自动识别密码并解析下载；登录完全在官方网页或官方工具内完成，不保存账号密码。")
                }
            }

            }
            .formStyle(.grouped)
            .tabItem { Label("网盘", systemImage: "externaldrive") }
            .tag(SettingsTab.drives)
            .onAppear { refreshBaiduStatus() }
            .onReceive(NotificationCenter.default.publisher(for: BaiduDownloads.accountDidChangeNotification)) { _ in
                baiduStatus = BaiduDownloads.cachedAccountStatus
            }

            BrowserSetupView(token: store.engineToken)
                .tabItem { Label("浏览器扩展", systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.browser)

            Form {
            Section {
                VStack(alignment: .leading, spacing: 14) {

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 4) {
                            Text("配置指令").font(.system(size: 13, weight: .semibold))
                            SettingsHelp("复制这段指令发给 Agent 工具，即可按现有配置接入 IDM。")
                        }
                        Text(verbatim: AITool.universalPrompt(path: Self.mcpPath))
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.faint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line))

                        Button(aiCopied == "prompt" ? L("✓ 已复制配置指令") : L("一键复制配置指令")) {
                            AppInfo.copy(AITool.universalPrompt(path: Self.mcpPath))
                            aiCopied = "prompt"
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if aiCopied == "prompt" { aiCopied = nil } }
                        }
                        .buttonStyle(IDMPrimaryButtonStyle())
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("支持的工具").font(.system(size: 13, weight: .semibold))
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 8) {
                                ForEach(Array(AITool.featuredAgentTools.prefix(5)), id: \.self) { toolBadge($0) }
                            }
                            HStack(spacing: 8) {
                                ForEach(Array(AITool.featuredAgentTools.dropFirst(5)), id: \.self) { toolBadge($0) }
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            } header: {
                HStack(spacing: 4) {
                    Text("给 Agent 工具用（MCP）").font(.system(size: 13.5, weight: .semibold))
                    SettingsHelp("让 Agent 助手帮你提交下载、查看进度、暂停和继续。仅在本机运行，不能删除任务或本地文件。")
                }
            }
            }
            .formStyle(.grouped)
            .tabItem { Label("Agent 工具", systemImage: "sparkles") }
            .tag(SettingsTab.ai)

            AdvancedSettingsView()
                .tabItem { Label("高级设置", systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.advanced)
        }
        .onAppear {
            tab = settingsNav.requestedTab ?? .general
            settingsNav.requestedTab = nil
        }
        .onChange(of: settingsNav.requestedTab) { _, next in
            guard let next else { return }
            tab = next
            settingsNav.requestedTab = nil
        }
        .frame(width: Self.windowWidth, height: 480)   // 切换分页时保持窗口大小，长页面在页内滚动
        .tint(Theme.tint)
    }

    private static var mcpPath: String { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/idm-mcp").path }

    private func refreshBaiduStatus() {
        guard let exe = BaiduDownloads.executable else {
            baiduStatus = nil
            BaiduDownloads.updateCachedAccountStatus(nil)
            return
        }
        guard !checkingBaidu else { return }
        checkingBaidu = true
        Task {
            let st = await BaiduDownloads.checkAccountStatus(executable: exe)
            await MainActor.run {
                baiduStatus = st
                BaiduDownloads.updateCachedAccountStatus(st)
                checkingBaidu = false
            }
        }
    }

    private func componentPill(_ name: String, ready: Bool) -> some View {
        Label(name, systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ready ? Color(nsColor: .systemGreen) : Theme.tint)
    }

    private func driveRow<Info: View, Actions: View>(@ViewBuilder info: () -> Info, @ViewBuilder actions: () -> Actions) -> some View {
        let account = HStack(spacing: 12, content: info)
        let buttons = HStack(spacing: 8, content: actions)
        return ViewThatFits(in: .horizontal) {
            HStack {
                account
                Spacer()
                buttons
            }
            VStack(alignment: .leading, spacing: 8) {
                account
                buttons.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.vertical, 3)
    }

    private func providerBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 32, height: 32)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func toolBadge(_ name: String) -> some View {
        Text(name)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.faint, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
    }

    private func dirRow(_ title: String, key: String, current: URL) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(Folders.displayName(current)).foregroundStyle(Theme.sub).lineLimit(1).truncationMode(.middle)
                    .help(current.path)
                Button("更改…") {
                    let p = NSOpenPanel()
                    p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                    p.directoryURL = current; p.prompt = L("选择")
                    if p.runModal() == .OK, let u = p.url { UserDefaults.standard.set(u.path, forKey: key); dirsVersion += 1 }
                }
                .buttonStyle(IDMSecondaryButtonStyle())
                if UserDefaults.standard.string(forKey: key) != nil {
                    Button("恢复默认") { UserDefaults.standard.removeObject(forKey: key); dirsVersion += 1 }
                        .buttonStyle(IDMSecondaryButtonStyle())
                }
            }
        }
    }
}

/// 「自动检查更新」：单独观察 UpdateChecker，关掉时侧栏的新版本提示立即消失
private struct UpdateToggle: View {
    @ObservedObject var checker: UpdateChecker
    var body: some View {
        SettingsToggle("自动检查更新", isOn: $checker.automatic,
                       help: "每天最多访问一次 GitHub 查询最新版本，不上传任何数据")
    }
}

struct SubtitleSettingsSection: View {
    @AppStorage(SubtitleTranscriber.modelPathKey) private var transcriptionModel = ""
    private static let manualTag = "__manual__"
    @State private var config = SubtitlePolishConfig.current
    @State private var keyInput = ""
    @State private var manualModel = false
    @State private var testing = false
    @State private var testResult: (ok: Bool, message: String)?
    @State private var copiedOllamaCmd = false
    @State private var showOllamaGuide = false
    @State private var customOllamaModel = ""
    @State private var installingWhisper = false
    @State private var whisperRefreshTick = 0
    @State private var cliStatus: (ok: Bool, message: String)?
    @State private var hasWhisper = SubtitleTranscriber.whisperPath != nil
    @ObservedObject private var modelDownloader = WhisperModelDownloader.shared
    @ObservedObject private var ollamaManager = OllamaModelManager.shared

    private var modelChoice: Binding<String> {
        Binding(
            get: { manualModel ? Self.manualTag : config.model },
            set: { value in
                if value == Self.manualTag {
                    manualModel = true
                } else {
                    manualModel = false
                    config.model = value
                    config.selectedModels[config.provider.rawValue] = value
                    SubtitlePolishConfig.current = config
                }
            }
        )
    }

    private var aiStatusBadge: (text: String, ready: Bool) {
        if !config.aiEnabled {
            return (L("未启用"), false)
        }
        if config.isConfiguredForAI {
            return (String(format: L("已就绪 · %@ (%@)"), config.provider.displayName, config.model), true)
        }
        if config.provider.needsAPIKey && !config.hasKeyForCurrentProvider {
            return (L("待填写 API 密钥"), false)
        }
        return (L("待完善配置"), false)
    }

    var body: some View {
        // 1. 基础字幕处理（零配置、离线）
        Section {
            SettingsToggle("清理自动字幕重叠与断句", isOn: $config.autoCleanStructure,
                           help: "勾选下载字幕时自动建独立文件夹，清理滚动重复行并按标准语言代码命名（如 .en.srt / .zh-en.srt）；原字幕隐藏备份，可随时右键恢复。")
                .onChange(of: config.autoCleanStructure) { SubtitlePolishConfig.current = config }
        } header: {
            Text("基础字幕处理").font(.system(size: 13.5, weight: .semibold))
        }

        // 2. AI 字幕翻译与校对（放在 Whisper 前面，打开即见）
        Section {
            SettingsToggle("在任务中提供 AI 字幕校对与翻译", isOn: $config.aiEnabled,
                           help: "新建任务时可以选择保留原字幕，或使用本机模型或云端服务翻译和校对。关闭后仍可下载视频和原字幕。")
                .onChange(of: config.aiEnabled) {
                    SubtitlePolishConfig.current = config
                    if config.aiEnabled && config.provider == .ollama {
                        ollamaManager.refresh()
                    }
                }

            if config.aiEnabled {
                Picker("服务商", selection: $config.provider) {
                    ForEach(SubtitlePolishConfig.Provider.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .onChange(of: config.provider) {
                    keyInput = ""
                    testResult = nil
                    if !config.provider.needsBaseURLInput {
                        config.baseURL = config.provider.defaultBaseURL
                    }
                    let list = config.availableModels
                    let saved = config.selectedModels[config.provider.rawValue]
                    if let saved, !saved.isEmpty {
                        config.model = saved
                        manualModel = !list.isEmpty && !list.contains(saved)
                    } else if let first = list.first {
                        config.model = first
                        manualModel = false
                    } else {
                        config.model = ""
                        manualModel = true
                    }
                    SubtitlePolishConfig.current = config
                    if config.provider == .ollama {
                        ollamaManager.refresh()
                    }
                }

                if config.provider == .ollama {
                    let isReachable = ollamaManager.reachable == true
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(isReachable ? Color(nsColor: .systemGreen) : (ollamaManager.reachable == false ? Theme.failed : Theme.sub.opacity(0.45)))
                                .frame(width: 7, height: 7)
                            Text(isReachable
                                 ? (ollamaManager.totalInstalledBytes > 0
                                    ? String(format: L("Ollama 已连接 · 已占 %@"), ByteCountFormatter.string(fromByteCount: ollamaManager.totalInstalledBytes, countStyle: .file))
                                    : L("Ollama 已连接 · 本机免费运行"))
                                 : (ollamaManager.checking ? L("正在检测本机 Ollama…") : L("未检测到运行中的 Ollama")))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.text)
                            SettingsHelp("点已安装的模型即可切换；未安装的直接点「下载」，不用开终端。")
                            Spacer()
                            Button(ollamaManager.checking ? L("检测中…") : L("重新检测")) {
                                ollamaManager.refresh()
                            }
                            .buttonStyle(IDMSecondaryButtonStyle())
                            .disabled(ollamaManager.checking)
                            Button(showOllamaGuide ? L("收起指引") : L("安装指引")) {
                                withAnimation(.easeInOut(duration: 0.16)) { showOllamaGuide.toggle() }
                            }
                            .buttonStyle(IDMSecondaryButtonStyle())
                        }

                        if showOllamaGuide {
                            HStack(spacing: 8) {
                                Button("下载 Ollama") {
                                    if let url = URL(string: "https://ollama.com") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .buttonStyle(IDMPrimaryButtonStyle())
                                SettingsHelp("安装并打开 Ollama 后，点上方「重新检测」就能直接下载模型。")
                                Spacer()
                                Text(verbatim: "ollama pull qwen3:8b")
                                    .font(.system(size: 12, design: .monospaced))
                                    .textSelection(.enabled)
                                Button {
                                    AppInfo.copy("ollama pull qwen3:8b")
                                    copiedOllamaCmd = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedOllamaCmd = false }
                                } label: {
                                    Label(copiedOllamaCmd ? L("已复制") : L("复制命令"),
                                          systemImage: copiedOllamaCmd ? "checkmark" : "doc.on.doc")
                                }
                                .buttonStyle(IDMSecondaryButtonStyle())
                                SettingsHelp("也可以在终端运行这条命令下载模型。")
                            }
                            .padding(10)
                            .background(Theme.faint, in: RoundedRectangle(cornerRadius: 8))
                        }

                        // 和下方 Whisper 同款的可视化本地翻译模型卡片列表
                        VStack(spacing: 0) {
                            ForEach(Array(OllamaModelManager.PresetModel.presets.enumerated()), id: \.element.id) { index, preset in
                                ollamaModelRow(
                                    id: preset.id,
                                    title: preset.title,
                                    sizeText: preset.sizeText,
                                    subtitle: L(preset.subtitle),
                                    recommended: preset.recommended,
                                    isReachable: isReachable
                                )
                                if index < OllamaModelManager.PresetModel.presets.count - 1 || !ollamaManager.extraInstalledModels.isEmpty {
                                    Divider().padding(.leading, 42)
                                }
                            }
                            ForEach(Array(ollamaManager.extraInstalledModels.enumerated()), id: \.element) { index, extra in
                                ollamaModelRow(
                                    id: extra,
                                    title: extra,
                                    sizeText: ollamaManager.formattedSize(for: extra),
                                    subtitle: L("本机已安装的自定义 Ollama 模型"),
                                    recommended: false,
                                    isReachable: isReachable
                                )
                                if index < ollamaManager.extraInstalledModels.count - 1 {
                                    Divider().padding(.leading, 42)
                                }
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))

                        if isReachable {
                            HStack(spacing: 8) {
                                TextField("拉取其他模型", text: $customOllamaModel, prompt: Text("输入模型名（如 qwen3:8b、gemma3:12b）"))
                                    .textFieldStyle(.roundedBorder)
                                    .disabled(ollamaManager.activePullModel != nil)
                                Button("下载") {
                                    let name = customOllamaModel.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !name.isEmpty else { return }
                                    customOllamaModel = ""
                                    ollamaManager.pull(name) { selected in
                                        selectOllamaModel(selected)
                                    }
                                }
                                .buttonStyle(IDMSecondaryButtonStyle())
                                .disabled(customOllamaModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ollamaManager.activePullModel != nil)
                            }
                        }

                        if let st = ollamaManager.status {
                            Text(st.message)
                                .font(.system(size: 12))
                                .foregroundStyle(st.ok ? Color(nsColor: .systemGreen) : Theme.failed)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    if config.provider.needsBaseURLInput {
                        TextField("接口地址", text: $config.baseURL, prompt: Text("https://api.example.com/v1"))
                            .onChange(of: config.baseURL) { SubtitlePolishConfig.current = config; testResult = nil }
                    }

                    if config.provider.needsAPIKey {
                        LabeledContent {
                            SecureField("API 密钥", text: $keyInput,
                                        prompt: Text(config.hasKeyForCurrentProvider ? L("已保存，留空则不修改") : L("粘贴密钥")))
                                .labelsHidden()
                                .onSubmit { saveKey() }
                        } label: {
                            HStack(spacing: 4) {
                                Text("API 密钥")
                                SettingsHelp("密钥保存在本机。更换版本无需重新填写，留空会保留原密钥。")
                            }
                        }
                    }

                    Picker("模型", selection: modelChoice) {
                        ForEach(config.availableModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                        Divider()
                        Text("手动填写…").tag(Self.manualTag)
                    }

                    if manualModel {
                        TextField("模型名称", text: $config.model, prompt: Text("按服务商文档填写"))
                            .onChange(of: config.model) {
                                config.selectedModels[config.provider.rawValue] = config.model
                                SubtitlePolishConfig.current = config
                            }
                    }
                }

                SettingsToggle("外语视频默认生成双语字幕", isOn: $config.bilingual,
                               help: "上方显示中文，下方显示原文。")
                    .onChange(of: config.bilingual) { SubtitlePolishConfig.current = config }

                if config.provider != .ollama {
                    HStack(spacing: 8) {
                        Button(testing ? L("正在测试…") : L("测试连接")) { runTest() }
                            .buttonStyle(IDMSecondaryButtonStyle())
                            .disabled(testing || (config.provider.needsAPIKey && keyInput.isEmpty && !config.hasKeyForCurrentProvider) || config.effectiveBaseURL.isEmpty)
                        SettingsHelp("测试连接只读取服务商最新模型列表，不产生费用；连接成功后「模型」下拉框会自动更新为最新可用模型。")
                        Spacer()
                        if config.provider.needsAPIKey {
                            if !keyInput.isEmpty {
                                Button("保存密钥") { saveKey() }
                                    .buttonStyle(IDMPrimaryButtonStyle())
                            } else if config.hasKeyForCurrentProvider {
                                Button("删除密钥", role: .destructive) { deleteKey() }
                                    .buttonStyle(IDMDangerButtonStyle())
                            }
                        }
                    }

                    if let testResult {
                        Text(testResult.message)
                            .font(.system(size: 12))
                            .foregroundStyle(testResult.ok ? Color(nsColor: .systemGreen) : Theme.failed)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                }
            }
        } header: {
            HStack {
                Text("AI 字幕翻译与校对").font(.system(size: 13.5, weight: .semibold))
                Spacer()
                let badge = aiStatusBadge
                HStack(spacing: 5) {
                    Circle()
                        .fill(badge.ready ? Color(nsColor: .systemGreen) : Theme.sub.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Text(badge.text)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(badge.ready ? Color(nsColor: .systemGreen) : Theme.sub)
                }
            }
        }
        .onAppear {
            syncLocalModelsState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            syncLocalModelsState()
        }

        // 3. 无字幕视频本地语音转写（与 AI 翻译解耦，可选进阶）
        Section {
            let currentModelExists = !transcriptionModel.isEmpty && FileManager.default.isReadableFile(atPath: transcriptionModel)
            HStack {
                Text("本地语音转写模型")
                SettingsHelp("已下载的模型点击整行即可切换；模型保存在应用支持目录，关闭窗口也会继续下载并支持断点续传。")
                Spacer()
                Text(currentModelExists ? URL(fileURLWithPath: transcriptionModel).lastPathComponent : L("未选择"))
                    .lineLimit(1).foregroundStyle(Theme.sub)
                    .help(currentModelExists ? transcriptionModel : "")
                if currentModelExists {
                    Button("在访达中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: transcriptionModel)])
                    }
                    .buttonStyle(IDMSecondaryButtonStyle())
                }
            }
            HStack(spacing: 12) {
                statusPill("ffmpeg", ready: Thumbnails.ffmpeg != nil)
                statusPill("whisper-cli", ready: hasWhisper)
                statusPill(L("语音模型"), ready: currentModelExists)
                Spacer()
                if !hasWhisper && SubtitleTranscriber.brewPath != nil {
                    Button(installingWhisper ? L("正在安装…") : L("一键安装 whisper-cli")) {
                        installingWhisper = true
                        cliStatus = nil
                        Task {
                            let res = await SubtitleTranscriber.installWhisperCLI()
                            await MainActor.run {
                                installingWhisper = false
                                hasWhisper = SubtitleTranscriber.whisperPath != nil
                                cliStatus = res
                            }
                        }
                    }
                    .buttonStyle(IDMSecondaryButtonStyle())
                    .disabled(installingWhisper)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(SubtitleTranscriber.PresetModel.presets.enumerated()), id: \.element.id) { index, preset in
                    let localFile = SubtitleTranscriber.localURL(for: preset)
                    let isActive = localFile != nil && localFile?.path == transcriptionModel
                    let isDownloading = modelDownloader.activeModelID == preset.id
                    let hasPartial = localFile == nil && SubtitleTranscriber.partialBytes(for: preset) > 0
                    let canSelectRow = localFile != nil && !isActive && modelDownloader.activeModelID == nil
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(isActive ? Color.green : (localFile != nil ? Theme.sub : Theme.sub.opacity(0.35)))
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(L(preset.title))
                                        .font(.system(size: 13.5, weight: .semibold))
                                    SettingsHelp(preset.subtitle)
                                    if preset.recommended {
                                        Text("推荐")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Theme.tint)
                                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                                            .background(Capsule().fill(Theme.tint.opacity(0.14)))
                                    }
                                    Text("\(preset.sizeMB) MB")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.sub)
                                }
                            }
                            Spacer()
                            if isDownloading {
                                Text("\(Int(modelDownloader.progress * 100))%")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.sub)
                                Button("暂停") { modelDownloader.cancel() }
                                    .buttonStyle(IDMSecondaryButtonStyle())
                            } else if isActive {
                                Text("当前使用")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Color.green)
                                if let file = localFile {
                                    Button("删除") { confirmDeleteWhisperModel(preset: preset, file: file) }
                                        .buttonStyle(IDMDangerButtonStyle())
                                        .disabled(modelDownloader.activeModelID != nil)
                                }
                            } else if let file = localFile {
                                Text("已下载")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.sub)
                                Button("删除") { confirmDeleteWhisperModel(preset: preset, file: file) }
                                    .buttonStyle(IDMDangerButtonStyle())
                                    .disabled(modelDownloader.activeModelID != nil)
                            } else {
                                Button(hasPartial ? L("继续下载") : L("下载")) {
                                    cliStatus = nil
                                    modelDownloader.start(preset)
                                }
                                .buttonStyle(IDMSecondaryButtonStyle())
                                .disabled(modelDownloader.activeModelID != nil)
                            }
                        }
                        if isDownloading {
                            ProgressView(value: modelDownloader.progress)
                                .progressViewStyle(.linear)
                                .tint(Color.green)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(isActive ? Color.green.opacity(0.06) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard canSelectRow else { return }
                        cliStatus = nil
                        modelDownloader.start(preset)
                    }
                    if index < SubtitleTranscriber.PresetModel.presets.count - 1 {
                        Divider().padding(.leading, 42)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
            .id(whisperRefreshTick)
            if let st = cliStatus ?? modelDownloader.status {
                Text(st.message)
                    .font(.system(size: 12))
                    .foregroundStyle(st.ok ? Color.green : Color.red)
            }
        } header: {
            HStack(spacing: 4) {
                Text("本地语音转写（Whisper）").font(.system(size: 13.5, weight: .semibold))
                SettingsHelp("视频没有字幕时，可用本机语音模型把原声转成字幕（可选）。只需翻译平台已有字幕时不用下载。")
            }
        }
    }

    @ViewBuilder
    private func ollamaModelRow(id: String, title: String, sizeText: String?, subtitle: String, recommended: Bool, isReachable: Bool) -> some View {
        let installed = ollamaManager.isInstalled(id)
        let isActive = installed && (config.model == id || config.model == "\(id):latest" || id == "\(config.model):latest")
        let isPulling = ollamaManager.activePullModel == id
        let canSelect = installed && !isActive && ollamaManager.activePullModel == nil

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(isActive ? Color.green : (installed ? Theme.sub : Theme.sub.opacity(0.35)))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: title)
                            .font(.system(size: 13.5, weight: .semibold))
                        SettingsHelp(subtitle)
                        if recommended {
                            Text("推荐")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.tint)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(Theme.tint.opacity(0.14)))
                        }
                        if let sizeText {
                            Text(verbatim: sizeText)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.sub)
                        }
                    }
                }
                Spacer()
                if isPulling {
                    Text("\(Int(ollamaManager.pullProgress * 100))%")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.sub)
                    Button("取消") { ollamaManager.cancelPull() }
                        .buttonStyle(IDMSecondaryButtonStyle())
                } else if ollamaManager.deletingModel == id {
                    Text("删除中…")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                } else if isActive {
                    Text("当前使用")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.green)
                    Button("删除") { confirmDeleteOllamaModel(id) }
                        .buttonStyle(IDMDangerButtonStyle())
                        .disabled(ollamaManager.activePullModel != nil || ollamaManager.deletingModel != nil)
                } else if installed {
                    Text("已安装")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    Button("删除") { confirmDeleteOllamaModel(id) }
                        .buttonStyle(IDMDangerButtonStyle())
                        .disabled(ollamaManager.activePullModel != nil || ollamaManager.deletingModel != nil)
                } else {
                    Button("下载") {
                        ollamaManager.pull(id) { selected in
                            selectOllamaModel(selected)
                        }
                    }
                    .buttonStyle(IDMSecondaryButtonStyle())
                    .disabled(!isReachable || ollamaManager.activePullModel != nil || ollamaManager.deletingModel != nil)
                }
            }
            if isPulling {
                ProgressView(value: ollamaManager.pullProgress)
                    .progressViewStyle(.linear)
                    .tint(Color.green)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(isActive ? Color.green.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            guard canSelect else { return }
            selectOllamaModel(id)
        }
    }

    private func selectOllamaModel(_ id: String) {
        manualModel = false
        config.model = id
        config.selectedModels[SubtitlePolishConfig.Provider.ollama.rawValue] = id
        SubtitlePolishConfig.current = config
        ollamaManager.status = (true, String(format: L("已切换为本机模型 %@"), id))
    }

    private func confirmDeleteOllamaModel(_ id: String) {
        let alert = NSAlert()
        alert.messageText = String(format: L("删除本机模型 %@？"), id)
        alert.informativeText = L("将通过 Ollama 彻底移除该模型以释放磁盘空间，后续随时可重新下载。")
        alert.addButton(withTitle: L("确认删除"))
        alert.addButton(withTitle: L("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        ollamaManager.delete(id) { remaining in
            if config.model == id || config.model == "\(id):latest" {
                let next = remaining.first ?? ""
                config.model = next
                config.selectedModels[SubtitlePolishConfig.Provider.ollama.rawValue] = next
                SubtitlePolishConfig.current = config
            }
        }
    }

    private func syncLocalModelsState() {
        config = SubtitlePolishConfig.current
        let list = config.availableModels
        manualModel = !config.model.isEmpty && !list.isEmpty && !list.contains(config.model)
        hasWhisper = SubtitleTranscriber.whisperPath != nil
        // 若用户在访达里删掉了当前选中的 Whisper 模型，自动切到其余已下载模型或清空
        if !transcriptionModel.isEmpty && !FileManager.default.isReadableFile(atPath: transcriptionModel) {
            let fallback = SubtitleTranscriber.PresetModel.presets.compactMap { SubtitleTranscriber.localURL(for: $0) }.first
            transcriptionModel = fallback?.path ?? ""
        }
        whisperRefreshTick += 1
        if config.provider == .ollama {
            ollamaManager.refresh()
        }
    }

    private func confirmDeleteWhisperModel(preset: SubtitleTranscriber.PresetModel, file: URL) {
        let alert = NSAlert()
        alert.messageText = String(format: L("删除本地语音模型 %@？"), L(preset.title))
        alert.informativeText = L("模型文件将移到废纸篓以释放磁盘空间，后续随时可重新下载。")
        alert.addButton(withTitle: L("移到废纸篓"))
        alert.addButton(withTitle: L("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
            if transcriptionModel == file.path {
                let fallback = SubtitleTranscriber.PresetModel.presets.compactMap { SubtitleTranscriber.localURL(for: $0) }.first
                transcriptionModel = fallback?.path ?? ""
            }
            whisperRefreshTick += 1
            cliStatus = (true, String(format: L("已将语音模型 %@ 移到废纸篓"), L(preset.title)))
        } catch {
            cliStatus = (false, error.localizedDescription)
        }
    }

    private func statusPill(_ label: String, ready: Bool) -> some View {
        Label(label, systemImage: ready ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ready ? Color.green : Theme.sub)
    }

    private func saveKey() {
        let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        config.apiKeys[config.provider.rawValue] = trimmed
        SubtitlePolishConfig.current = config
        keyInput = ""
        runTest()
    }

    private func deleteKey() {
        config.apiKeys.removeValue(forKey: config.provider.rawValue)
        SubtitlePolishConfig.current = config
        keyInput = ""
        testResult = nil
    }

    private func runTest() {
        testing = true
        testResult = nil
        let snapshot = config
        let requestedProvider = snapshot.provider
        let requestedBase = snapshot.effectiveBaseURL
        let pendingKey = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let res = await SubtitlePolisher.testAndFetchModels(config: snapshot, overrideKey: pendingKey.isEmpty ? nil : pendingKey)
            // 异步测试期间若用户已切换服务或接口地址，丢弃过期结果，杜绝密钥串用
            guard config.provider == requestedProvider, config.effectiveBaseURL == requestedBase else {
                return
            }
            testing = false
            if res.ok, !pendingKey.isEmpty {
                config.apiKeys[requestedProvider.rawValue] = pendingKey
                keyInput = ""
            }
            if !res.models.isEmpty {
                config.fetchedModels[requestedProvider.rawValue] = res.models
                if !manualModel, !res.models.contains(config.model) {
                    config.model = res.models[0]
                    config.selectedModels[requestedProvider.rawValue] = res.models[0]
                } else if manualModel, res.models.contains(config.model) {
                    manualModel = false
                }
            }
            SubtitlePolishConfig.current = config
            testResult = (res.ok, res.message)
            if requestedProvider == .ollama {
                showOllamaGuide = !res.ok || res.models.isEmpty
            }
        }
    }
}
