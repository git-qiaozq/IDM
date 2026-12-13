import AppKit
import SwiftUI
import WebKit

/// 百度网盘内置组件安装与官方 OAuth 2.0 网页授权窗口：
/// 自动校验并安装官方 bdpan 组件，在窗口内（或默认浏览器）完成官方网页授权并单次领取保存本地加密凭证。
@MainActor
final class BaiduLoginWindow: NSObject, NSWindowDelegate {
    private static var currentWindow: NSWindow?
    private static var activeDelegate: BaiduLoginWindow?
    private var onFinish: ((Bool) -> Void)?

    static func present(forceReauth: Bool = false, onDone: @escaping (Bool) -> Void) {
        if let old = currentWindow {
            activeDelegate?.onFinish = nil
            old.delegate = nil
            old.close()
            currentWindow = nil
            activeDelegate = nil
        }

        let holder = BaiduLoginWindow()
        var finished = false
        let finish: (Bool) -> Void = { ok in
            guard !finished else { return }
            finished = true
            holder.onFinish = nil
            let win = currentWindow
            currentWindow = nil
            activeDelegate = nil
            win?.delegate = nil
            win?.close()
            onDone(ok)
        }
        holder.onFinish = finish

        let view = BaiduLoginView(forceReauth: forceReauth, onDone: finish)
        let host = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: host)
        win.title = L("登录百度网盘")
        win.styleMask = [.titled, .closable, .resizable]
        win.setContentSize(NSSize(width: 960, height: 680))
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = holder
        currentWindow = win
        activeDelegate = holder
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let cb = onFinish
        onFinish = nil
        if Self.currentWindow === (notification.object as? NSWindow) {
            Self.currentWindow = nil
            Self.activeDelegate = nil
        }
        cb?(false)
    }
}

struct BaiduLoginView: View {
    private enum Phase: Equatable {
        case notice
        case webAuth(URL)
    }

    let forceReauth: Bool
    var onDone: (Bool) -> Void

    @State private var phase: Phase = .notice
    @State private var installedExe: URL? = BaiduDownloads.executable
    @State private var needsUpgrade: Bool = BaiduDownloads.cachedAccountStatus?.needsUpgrade ?? false
    @State private var busyText: String?
    @State private var errorMessage: String?
    @State private var webStatus: String = L("请在下方百度官方页面登录并点击「确认授权」，完成后会自动关联")
    @State private var openedInBrowser = false
    @State private var claiming = false

    var body: some View {
        Group {
            switch phase {
            case .notice:
                noticeView
            case .webAuth(let authURL):
                webAuthView(authURL: authURL)
            }
        }
        .frame(minWidth: 820, minHeight: 580)
        .tint(Theme.tint)
        .task { await preflightExistingInstall() }
    }

    private var primaryActionTitle: String {
        if installedExe == nil { return L("同意须知并安装登录") }
        if needsUpgrade { return L("同意须知并升级登录") }
        return L("同意须知并继续")
    }

    private var subtitleText: String {
        if installedExe == nil {
            return L("首次使用将从百度官方源下载并校验 bdpan 组件，随后打开百度官方页面完成账号授权。")
        }
        if needsUpgrade {
            return L("检测到本机 bdpan 版本较旧，同意后将自动升级至官方新版并打开授权页面。")
        }
        return L("将在百度网盘官方页面完成 OAuth 2.0 授权，IDM 不接触也不保存你的百度账号密码。")
    }

    private var noticeView: some View {
        VStack {
            Spacer(minLength: 24)
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Text("度")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color(red: 0.0, green: 0.53, blue: 0.91), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("百度网盘官方授权")
                            .font(.system(size: 17, weight: .semibold))
                        Text(subtitleText)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Label("安全须知与权限范围", systemImage: "checkmark.shield.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.tint)

                    noticeBullet(L("仅访问百度网盘「我的应用数据 → bdpan」专属目录与剩余空间信息，不会读取网盘其他私人文件。"))
                    noticeBullet(L("请仅在本人可信设备完成授权；在公共或他人电脑使用完毕后，请在「设置 → 网盘」点击「退出」彻底清除本地凭证。"))
                    noticeBullet(L("请妥善备份网盘重要数据，切勿在公开仓库、截图或对话中泄露本地配置与授权链接。"))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.faint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))

                if let err = errorMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.failed)
                        Text(err)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.failed)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.failed.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if let busy = busyText {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(busy)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Button(L("查看官方说明")) {
                        NSWorkspace.shared.open(BaiduDownloads.setupURL)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12.5))

                    Spacer()

                    Button(L("取消")) { onDone(false) }
                        .controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                        .disabled(busyText != nil)

                    Button(primaryActionTitle) {
                        Task { await confirmAndPrepareAuth() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(busyText != nil)
                }
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 540)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
            Spacer(minLength: 24)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.window)
    }

    private func noticeBullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func webAuthView(authURL: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield").foregroundStyle(Theme.tint)
                Text(webStatus)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if claiming {
                    ProgressView().controlSize(.small)
                }
                Button(L("在浏览器打开")) {
                    NSWorkspace.shared.open(authURL)
                    openedInBrowser = true
                    webStatus = L("已在浏览器打开；看到「授权成功」后请点右侧「已完成授权」")
                }
                .disabled(claiming)

                if openedInBrowser {
                    Button(L("已完成授权")) {
                        Task { await claimAuthorization(autoTriggered: false) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(claiming)
                } else {
                    Button(L("已完成授权")) {
                        Task { await claimAuthorization(autoTriggered: false) }
                    }
                    .disabled(claiming)
                }

                Button(L("刷新链接")) {
                    Task { await refreshAuthURL() }
                }
                .disabled(claiming)

                Button(L("取消")) { onDone(false) }
            }
            .padding(.horizontal, 16)
            .frame(height: 46)

            Divider()

            BaiduOAuthWebView(url: authURL) {
                Task { await claimAuthorization(autoTriggered: true) }
            }
        }
    }

    private func preflightExistingInstall() async {
        installedExe = BaiduDownloads.executable
        guard let exe = installedExe else { return }
        let st = await BaiduDownloads.checkAccountStatus(executable: exe)
        BaiduDownloads.updateCachedAccountStatus(st)
        needsUpgrade = st.needsUpgrade || !BaiduDownloads.supportsUnifiedLogin(executable: exe)
        if !forceReauth, st.authorized, !needsUpgrade {
            onDone(true)
        }
    }

    private func confirmAndPrepareAuth() async {
        guard busyText == nil else { return }
        errorMessage = nil

        var exe = BaiduDownloads.executable
        let mustInstall = exe == nil || needsUpgrade || (exe.map { !BaiduDownloads.supportsUnifiedLogin(executable: $0) } ?? true)
        if mustInstall {
            busyText = L("正在下载并校验百度官方 bdpan 组件…")
            do {
                let installed = try await BaiduDownloads.installOfficialCLI()
                exe = installed
                installedExe = installed
                needsUpgrade = false
            } catch {
                busyText = nil
                errorMessage = error.localizedDescription
                return
            }
        }

        guard let validExe = exe else {
            busyText = nil
            errorMessage = L("未找到可用的 bdpan 组件，请重试安装。")
            return
        }

        if forceReauth {
            busyText = L("正在切换百度网盘登录会话…")
            _ = await BaiduDownloads.logout(executable: validExe)
        }

        busyText = L("正在获取百度网盘官方授权页面…")
        var step = await BaiduDownloads.startLogin(executable: validExe, confirmed: true)
        if case .upgradeRequired = step {
            busyText = L("正在更新官方 bdpan 组件…")
            do {
                let upgraded = try await BaiduDownloads.installOfficialCLI()
                installedExe = upgraded
                needsUpgrade = false
                step = await BaiduDownloads.startLogin(executable: upgraded, confirmed: true)
            } catch {
                busyText = nil
                errorMessage = error.localizedDescription
                return
            }
        }

        busyText = nil
        switch step {
        case .authenticated:
            let st = await BaiduDownloads.checkAccountStatus(executable: installedExe ?? validExe)
            BaiduDownloads.updateCachedAccountStatus(st)
            onDone(true)
        case .authorizationRequired(let authURL, _):
            openedInBrowser = false
            webStatus = L("请在下方百度官方页面登录并点击「确认授权」，完成后会自动关联")
            phase = .webAuth(authURL)
        case .confirmationRequired(let msg):
            errorMessage = msg ?? L("请先确认安全须知后再继续。")
        case .upgradeRequired(let msg):
            needsUpgrade = true
            errorMessage = msg ?? L("当前 bdpan 版本过旧，请升级后重试。")
        case .failed(let msg):
            errorMessage = msg
        }
    }

    private func refreshAuthURL() async {
        guard !claiming, let exe = installedExe ?? BaiduDownloads.executable else { return }
        claiming = true
        webStatus = L("正在刷新官方授权链接…")
        let step = await BaiduDownloads.startLogin(executable: exe, confirmed: true)
        claiming = false
        switch step {
        case .authenticated:
            let st = await BaiduDownloads.checkAccountStatus(executable: exe)
            BaiduDownloads.updateCachedAccountStatus(st)
            onDone(true)
        case .authorizationRequired(let newURL, _):
            openedInBrowser = false
            webStatus = L("已刷新授权页面，请在下方登录并点击「确认授权」")
            phase = .webAuth(newURL)
        case .failed(let msg):
            webStatus = msg
        case .confirmationRequired, .upgradeRequired:
            phase = .notice
        }
    }

    private func claimAuthorization(autoTriggered: Bool) async {
        guard !claiming, let exe = installedExe ?? BaiduDownloads.executable else { return }
        claiming = true
        webStatus = L("正在验证并保存百度网盘授权凭证…")
        let step = await BaiduDownloads.claimLogin(executable: exe)
        switch step {
        case .authenticated:
            let st = await BaiduDownloads.checkAccountStatus(executable: exe)
            BaiduDownloads.updateCachedAccountStatus(st)
            webStatus = st.message
            claiming = false
            onDone(true)
        case .authorizationRequired(let nextURL, _):
            claiming = false
            openedInBrowser = false
            webStatus = L("尚未完成授权，请在下方页面点击「确认授权」后再继续")
            phase = .webAuth(nextURL)
        case .confirmationRequired:
            // 单次领取时尚未在网页点击确认授权，自动用本会话确认换发新授权页，避免停留在已失效链接
            let refreshed = await BaiduDownloads.startLogin(executable: exe, confirmed: true)
            claiming = false
            switch refreshed {
            case .authenticated:
                let st = await BaiduDownloads.checkAccountStatus(executable: exe)
                BaiduDownloads.updateCachedAccountStatus(st)
                onDone(true)
            case .authorizationRequired(let freshURL, _):
                let wasBrowser = openedInBrowser
                openedInBrowser = false
                webStatus = wasBrowser
                    ? L("网页尚未完成授权，已刷新链接；请重新点「在浏览器打开」或在下方网页授权")
                    : L("网页尚未完成授权，已为你刷新授权页面，请点击「确认授权」")
                phase = .webAuth(freshURL)
            default:
                webStatus = L("未检测到网页授权完成，请点击「刷新链接」后重试")
            }
        case .upgradeRequired(let msg):
            claiming = false
            needsUpgrade = true
            errorMessage = msg
            phase = .notice
        case .failed(let msg):
            claiming = false
            if !autoTriggered {
                webStatus = msg
            }
        }
    }
}

private struct BaiduOAuthWebView: NSViewRepresentable {
    let url: URL
    var onAuthorized: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url, onAuthorized: onAuthorized)
    }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.load(URLRequest(url: url))
        context.coordinator.startObserving(webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.currentURL != url else { return }
        context.coordinator.reset(to: url, webView: webView)
    }

    @MainActor
    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        var currentURL: URL
        let onAuthorized: () -> Void
        nonisolated(unsafe) private var timer: Timer?
        private var completed = false

        init(url: URL, onAuthorized: @escaping () -> Void) {
            self.currentURL = url
            self.onAuthorized = onAuthorized
        }

        deinit { timer?.invalidate() }

        func reset(to newURL: URL, webView: WKWebView) {
            currentURL = newURL
            completed = false
            webView.load(URLRequest(url: newURL))
            startObserving(webView)
        }

        func startObserving(_ webView: WKWebView) {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak webView] _ in
                MainActor.assumeIsolated {
                    guard let self, let webView, !self.completed else { return }
                    self.inspectPageState(webView)
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            inspectPageState(webView)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let target = navigationAction.request.url {
                webView.load(URLRequest(url: target))
            }
            return nil
        }

        private func inspectPageState(_ webView: WKWebView) {
            guard !completed else { return }
            if let path = webView.url?.path, path.contains("/authSuccess") {
                finish()
                return
            }
            let script = """
            (function() {
                var p = (window.location && window.location.pathname) || '';
                if (p.indexOf('/authSuccess') !== -1) return 'success';
                if (document.querySelector('.osp-authorize-success')) return 'success';
                return '';
            })()
            """
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.completed else { return }
                    if (result as? String) == "success" {
                        self.finish()
                    }
                }
            }
        }

        private func finish() {
            guard !completed else { return }
            completed = true
            timer?.invalidate()
            onAuthorized()
        }
    }
}
