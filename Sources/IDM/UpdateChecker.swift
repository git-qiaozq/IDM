import AppKit
import CryptoKit

/// 每天最多自动检查一次 GitHub 上的最新正式版，忽略预发布版本。
/// 有新版时在 App 里下载本机芯片对应的安装包（显示进度）→ 对 GitHub 给的 SHA-256 → 核对 bundle id、版本号和签名 →
/// 任务空闲后再替换应用并重新打开。没有写权限时走系统授权框。
/// App 自己下载的文件不带隔离标记，Gatekeeper 不会拦新版
@MainActor
final class UpdateChecker: ObservableObject {
    struct Release: Equatable, Codable {
        let version: String
        let page: URL
        /// The zip to install; nil when the release has none (then the button opens the release page).
        let asset: URL?
        /// "sha256:…" from GitHub's asset listing.
        let digest: String?
        /// Bullets of the release's "更新内容" section.
        let notes: [String]
    }

    /// 本机签名的正式版保留正式发布记录。公开安装包不含它读取字幕密钥所需的组件。
    enum Channel: Equatable {
        case development, localRelease, publicRelease

        init(development: Bool, hasReceipt: Bool, hasHelper: Bool) {
            if development { self = .development }
            else if hasReceipt || hasHelper { self = .localRelease }
            else { self = .publicRelease }
        }

        static func detect(in bundle: Bundle) -> Self {
            let helper = bundle.bundleURL.appendingPathComponent("Contents/MacOS/idm-subtitle-keychain")
            return Self(development: bundle.object(forInfoDictionaryKey: "SDDevBuild") as? String == "1",
                        hasReceipt: bundle.object(forInfoDictionaryKey: "IDMSubtitleHelperSHA256") != nil,
                        hasHelper: FileManager.default.fileExists(atPath: helper.path))
        }

        var guidance: String? {
            switch self {
            case .development: L("当前使用 IDM 开发版。请查看发布说明，或从项目源码构建新版本。")
            case .localRelease: L("当前正式版使用本机签名的字幕钥匙串组件。直接安装公开版会替换该组件，已存密钥可能无法自动启用。请按本机升级步骤保留签名和组件。")
            case .publicRelease: nil
            }
        }
    }

    static var localUpgradeGuide: URL {
        let page = AppInfo.repository.appendingPathComponent("blob/main/CUSTOM.md")
        var link = URLComponents(url: page, resolvingAgainstBaseURL: false)
        link?.fragment = "字幕钥匙串与本机签名"
        return link?.url ?? page
    }

    enum RestartReason: Equatable {
        case update, language
    }

    enum Phase: Equatable {
        case idle
        case checking
        case waitingForTasks(RestartReason)
        case downloading(Double)
        case installing
    }

    /// 测试可用本机样本验证等待和取消，不替换正在运行的应用。
    struct Delivery {
        var download: @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> URL = UpdateChecker.download
        var prepare: @Sendable (URL, Release) throws -> URL = UpdateChecker.prepare
        var replaceAndReopen: @MainActor (URL) throws -> Void = { app in
            try UpdateChecker.swapAndRelaunch(with: app)
            QuitCoordinator.terminateForRelaunch()
        }
    }

    let channel: Channel
    var allowsInstallation: Bool { channel == .publicRelease }
    private let delivery: Delivery
    var hasBlockingWork: @MainActor () -> Bool = { false }
    private var waitTask: Task<Void, Never>?
    private var discardOnCancel: (() -> Void)?

    init(channel: Channel = .detect(in: .main), delivery: Delivery = Delivery()) {
        self.channel = channel
        self.delivery = delivery
    }

    /// 语言切换和更新共用一个等待位置。检查和实际切换都在主线程连续完成。
    private func whenIdle(_ reason: RestartReason, discard: (() -> Void)? = nil,
                          perform: @escaping @MainActor () -> Void) {
        guard hasBlockingWork() else { perform(); return }
        phase = .waitingForTasks(reason)
        discardOnCancel = discard
        waitTask = Task { [weak self] in
            while self?.hasBlockingWork() == true {
                do { try await Task.sleep(for: .milliseconds(300)) }
                catch { return }
            }
            guard let self, !Task.isCancelled else { return }
            self.waitTask = nil
            self.discardOnCancel = nil
            self.phase = .idle
            perform()
        }
    }

    func cancelWaiting() {
        guard case .waitingForTasks = phase else { return }
        waitTask?.cancel()
        waitTask = nil
        discardOnCancel?()
        discardOnCancel = nil
        phase = .idle
    }

    func reopenForLanguage(_ reopen: @escaping @MainActor () -> Void) {
        guard phase == .idle else { return }
        whenIdle(.language, perform: reopen)
    }

    @Published private(set) var available: Release?
    @Published private(set) var phase: Phase = .idle
    @Published var automatic = UserDefaults.standard.object(forKey: Keys.automatic) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(automatic, forKey: Keys.automatic)
            if automatic { checkIfDue() } else { available = nil }
        }
    }

    /// `IDM_UPDATE_FEED=<url>` stands in for GitHub's answer (a file:// JSON in tests of the install flow).
    private static var latestAPI: URL {
        ProcessInfo.processInfo.environment["IDM_UPDATE_FEED"].flatMap(URL.init(string:))
            ?? URL(string: AppInfo.releaseAPI + "/latest")!
    }

    private enum Keys {
        static let automatic = "updateAutoCheck"
        static let lastCheck = "idmUpdateLastCheck"
        static let latest = "idmUpdateLatestRelease"
    }

    private var noPublishedRelease = false

    /// On launch: use the answer from today's check, or ask GitHub if the last one is a day old.
    func checkIfDue() {
        // `IDM_PRETEND_UPDATE=9.9.9` shows the notice without a release (screenshots).
        if let pretend = ProcessInfo.processInfo.environment["IDM_PRETEND_UPDATE"] {
            available = Release(version: pretend, page: AppInfo.releases.appendingPathComponent("latest"),
                                asset: nil, digest: nil, notes: [])
            return
        }
        guard automatic, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: Keys.lastCheck) as? Date, Date().timeIntervalSince(last) < 86_400,
           ProcessInfo.processInfo.environment["IDM_UPDATE_FEED"] == nil {
            if let release = Self.usableCachedRelease(defaults.data(forKey: Keys.latest)) {
                show(release)
                return
            }
            // 无发布包时同样每天最多自动查询一次，仍允许手动检查。
            if defaults.data(forKey: Keys.latest) == nil { return }
        }
        Task { await check() }
    }

    nonisolated static func usableCachedRelease(_ data: Data?) -> Release? {
        guard let data, let release = try? JSONDecoder().decode(Release.self, from: data),
              let expected = releaseFromPage(release.page), expected.version == release.version,
              let url = release.asset, url == expected.asset else { return nil }
        return release
    }

    /// Asks GitHub now. Returns nil when offline or GitHub did not answer.
    @discardableResult
    func check() async -> Release? {
        var request = URLRequest(url: Self.latestAPI, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        noPublishedRelease = false
        let result = try? await GitHubAPI.data(for: request)
        if let (_, response) = result, (response as? HTTPURLResponse)?.statusCode == 404,
           request.url?.absoluteString == AppInfo.releaseAPI + "/latest" {
            // 新仓库还没有正式版时 latest 返回 404，保留本机记录。
            noPublishedRelease = true
            available = nil
            UserDefaults.standard.removeObject(forKey: Keys.latest)
            UserDefaults.standard.set(Date(), forKey: Keys.lastCheck)
            return nil
        }
        let release: Release
        if let (data, response) = result,
           (response as? HTTPURLResponse)?.statusCode ?? 200 == 200,
           let parsed = Self.parse(data) {
            release = parsed
        } else if ProcessInfo.processInfo.environment["IDM_UPDATE_FEED"] == nil,
                  let fallback = await Self.checkReleasePage() {
            release = fallback
        } else if ProcessInfo.processInfo.environment["IDM_UPDATE_FEED"] == nil,
                  let atomFallback = await Self.checkAtomFeed() {
            release = atomFallback
        } else { return nil }
        let defaults = UserDefaults.standard
        defaults.set(Date(), forKey: Keys.lastCheck)
        defaults.set(try? JSONEncoder().encode(release), forKey: Keys.latest)
        show(release)
        // `IDM_AUTO_INSTALL=1` (tests only, with IDM_UPDATE_FEED): install without the confirmation dialog.
        if ProcessInfo.processInfo.environment["IDM_AUTO_INSTALL"] != nil, let available { install(available) }
        return release
    }

    private nonisolated static func checkReleasePage() async -> Release? {
        let url = AppInfo.releases.appendingPathComponent("latest")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await LocalProxy.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url else { return nil }
        return releaseFromPage(finalURL)
    }

    private nonisolated static func checkAtomFeed() async -> Release? {
        let url = AppInfo.releases.appendingPathExtension("atom")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/atom+xml, application/xml", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await GitHubAPI.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let newest = parseAtomVersions(data).first,
              let page = URL(string: AppInfo.releases.absoluteString + "/tag/v\(newest)") else { return nil }
        return releaseFromPage(page)
    }

    /// 从 GitHub `releases.atom` 提取正式版的纯数字版本号，按版本号降序返回。
    nonisolated static func parseAtomVersions(_ data: Data) -> [String] {
        final class AtomLinkCollector: NSObject, XMLParserDelegate {
            var inEntry = false
            var closedFeed = false
            var hrefs: [String] = []

            func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
                if elementName == "entry" { inEntry = true }
                else if elementName == "link", inEntry, let href = attributeDict["href"] {
                    hrefs.append(href)
                }
            }

            func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
                if elementName == "entry" { inEntry = false }
                else if elementName == "feed" { closedFeed = true }
            }
        }
        let collector = AtomLinkCollector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        guard parser.parse(), collector.closedFeed else { return [] }
        let prefix = AppInfo.releases.absoluteString + "/tag/v"
        var unique = Set<String>()
        for href in collector.hrefs where href.hasPrefix(prefix) {
            let raw = String(href.dropFirst(prefix.count))
            let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { continue }
            unique.insert(raw)
        }
        return unique.sorted { isNewer($0, than: $1) }
    }

    nonisolated static func releaseFromPage(_ url: URL) -> Release? {
        let prefix = AppInfo.releases.absoluteString + "/tag/v"
        guard url.absoluteString.hasPrefix(prefix) else { return nil }
        let version = String(url.absoluteString.dropFirst(prefix.count))
        let numbers = version.split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count >= 2, numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        // API 不通或被限流时只拿得到版本号；附件名固定，地址能直接拼出来，照样走一键更新（发布说明缺省、无 digest）
        let chip = isAppleSilicon ? "AppleSilicon" : "Intel"
        let asset = URL(string: AppInfo.releases.absoluteString + "/download/v\(version)/IDM-\(version)-\(chip).zip")
        return Release(version: version, page: url, asset: asset, digest: nil, notes: [])
    }

    nonisolated static func parse(_ data: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let expected = releaseFromPage(page), tag == "v" + expected.version,
              let url = expected.asset else { return nil }
        let assets = json["assets"] as? [[String: Any]] ?? []
        let zip = assets.first {
            $0["name"] as? String == url.lastPathComponent &&
            $0["browser_download_url"] as? String == url.absoluteString
        }
        return Release(version: expected.version, page: page, asset: zip == nil ? nil : url,
                       digest: zip?["digest"] as? String,
                       notes: notes(json["body"] as? String ?? ""))
    }

    /// The "- " lines under the release's "更新内容" heading.
    nonisolated static func notes(_ body: String, isEnglish: Bool = AppLanguage.isEnglish) -> [String] {
        var inSection = false
        var lines: [String] = []
        for line in body.components(separatedBy: .newlines) {
            if line.hasPrefix("#") {
                let heading = line.replacingOccurrences(of: "’", with: "'")
                inSection = heading.contains(isEnglish ? "What's New" : "更新内容")
                continue
            }
            if inSection, line.hasPrefix("- ") { lines.append(String(line.dropFirst(2))) }
        }
        return lines
    }

    /// The menu's 检查更新…: asks now and says what it found.
    func checkFromMenu() {
        guard phase == .idle else { return }
        phase = .checking
        Task {
            let release = await check()
            phase = .idle
            if let release, Self.isNewer(release.version, than: AppInfo.version) {
                offer(release)
            } else {
                let alert = NSAlert()
                if noPublishedRelease {
                    alert.messageText = L("IDM 暂无正式版本")
                    alert.informativeText = L("可在“关于 IDM”中查看本机更新记录。")
                    alert.runModal()
                    return
                }
                alert.messageText = release == nil ? L("无法检查更新") : L("IDM 已是最新版本")
                alert.informativeText = release == nil ? L("连不上 GitHub：检查更新需要科学上网，请检查网络设置。") : String(localized: "当前版本 \(AppInfo.version)。")
                alert.runModal()
            }
        }
    }

    /// 「关于」右边的「立即升级」：点一下直接下载安装，不再弹确认框（11-04 用户定）。
    func startUpdate() {
        guard let available, phase == .idle else { return }
        guard allowsInstallation else { offer(available); return }
        if available.asset != nil { install(available); return }
        // 发布信息里没有本机芯片的安装包：重新查一次，发布已补齐时继续更新。
        phase = .checking
        Task {
            let refreshed = await check()
            phase = .idle
            if let refreshed, Self.isNewer(refreshed.version, than: AppInfo.version) {
                if refreshed.asset != nil { install(refreshed) } else { offer(refreshed) }
            } else if refreshed == nil {
                showRetryCheckAlert()
            }
        }
    }

    private func showRetryCheckAlert() {
        let alert = NSAlert()
        alert.messageText = L("暂时无法获取更新信息")
        alert.informativeText = L("连不上 GitHub：检查更新需要科学上网，请检查网络设置。")
        alert.addButton(withTitle: L("重试"))
        alert.addButton(withTitle: L("取消"))
        if alert.runModal() == .alertFirstButtonReturn { checkFromMenu() }
    }

    /// What is new, and one button that downloads, installs and reopens.
    private func offer(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = String(localized: "新版本 \(release.version) 可用")
        if let guidance = channel.guidance {
            alert.informativeText = ([guidance] + release.notes.prefix(6).map { "• " + $0 }).joined(separator: "\n")
            alert.addButton(withTitle: L("查看发布说明"))
            if channel == .localRelease { alert.addButton(withTitle: L("查看本机升级步骤")) }
            alert.addButton(withTitle: L("以后")).keyEquivalent = "\u{1b}"
            let response = alert.runModal()
            if response == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
            if channel == .localRelease && response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(Self.localUpgradeGuide)
            }
            return
        }
        var text = release.asset == nil ? String(localized: "当前版本 \(AppInfo.version)。暂时无法获取自动更新所需的安装包信息，请检查网络或代理设置后重试。") : String(localized: "当前版本 \(AppInfo.version)。IDM 将等待任务完成后更新并重新打开。等待期间可取消。")
        if !release.notes.isEmpty {
            text += "\n\n" + release.notes.prefix(6).map { "• " + $0 }.joined(separator: "\n")
        }
        alert.informativeText = text
        alert.addButton(withTitle: release.asset == nil ? L("重新检查") : L("更新并重新打开"))
        alert.addButton(withTitle: L("以后"))
        if release.asset == nil { alert.addButton(withTitle: L("前往下载页面")) }
        let response = alert.runModal()
        if response == .alertThirdButtonReturn, release.asset == nil { NSWorkspace.shared.open(release.page); return }
        guard response == .alertFirstButtonReturn else { return }
        if release.asset == nil { checkFromMenu() } else { install(release) }
    }

    // MARK: Installing

    func install(_ release: Release) {
        guard allowsInstallation, phase == .idle, let asset = release.asset else { return }
        whenIdle(.update) { [weak self] in
            self?.downloadAndPrepare(release, asset: asset)
        }
    }

    private func downloadAndPrepare(_ release: Release, asset: URL) {
        phase = .downloading(0)
        Task { [self] in
            do {
                let zip = try await delivery.download(asset) { [weak self] fraction in
                    Task { @MainActor [weak self] in
                        if case .downloading = self?.phase { self?.phase = .downloading(fraction) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: zip) }
                phase = .installing
                let prepare = delivery.prepare
                let app = try await Task.detached { try prepare(zip, release) }.value
                installPrepared(app)
            } catch {
                let wasDownloading: Bool
                if case .downloading = phase { wasDownloading = true } else { wasDownloading = false }
                phase = .idle
                let alert = NSAlert()
                alert.messageText = L("未能完成更新")
                let hint = wasDownloading ? L("更新包放在 GitHub 上，需要科学上网。请检查网络设置，或前往下载页面手动下载。") : L("更新文件无法使用，请重新下载后重试。")
                alert.informativeText = "\(error.localizedDescription)\n\n\(hint)"
                alert.addButton(withTitle: L("重试"))
                alert.addButton(withTitle: L("取消"))
                alert.addButton(withTitle: L("前往下载页面"))
                let response = alert.runModal()
                if response == .alertFirstButtonReturn { install(release) }
                else if response == .alertThirdButtonReturn { NSWorkspace.shared.open(release.page) }
            }
        }
    }

    /// 下载和校验完成后复用已解压的应用，安装失败不再让用户重复下载。
    private func installPrepared(_ app: URL) {
        // 在下载、解压或用户选择重试期间都可能新开任务。替换前必须再检查一次。
        whenIdle(.update, discard: { Self.discardPrepared(app) }) { [weak self] in
            self?.replacePrepared(app)
        }
    }

    private static func discardPrepared(_ app: URL) {
        let folder = app.deletingLastPathComponent()
        guard app.lastPathComponent == "IDM.app", folder.lastPathComponent.hasPrefix("idm-update-"),
              folder.deletingLastPathComponent().standardizedFileURL.path ==
                FileManager.default.temporaryDirectory.standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func replacePrepared(_ app: URL) {
        do {
            phase = .installing
            try delivery.replaceAndReopen(app)
        } catch {
            phase = .idle
            let alert = NSAlert()
            alert.messageText = L("未能自动安装更新")
            guard FileManager.default.fileExists(atPath: app.path) else {
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: L("好"))
                alert.runModal()
                return
            }
            alert.informativeText = String(localized: "\(error.localizedDescription)\n\n更新包已下载并校验。可以重试，或显示已下载的应用并手动替换；系统可能要求管理员授权。")
            alert.addButton(withTitle: L("重试安装"))
            alert.addButton(withTitle: L("显示已下载的应用"))
            alert.addButton(withTitle: L("取消"))
            let response = alert.runModal()
            if response == .alertFirstButtonReturn { installPrepared(app) }
            else if response == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([app]) }
            else { Self.discardPrepared(app) }
        }
    }

    struct UpdateError: LocalizedError {
        let errorDescription: String?
        var permissionDenied = false
        init(_ message: String, permissionDenied: Bool = false) {
            errorDescription = message
            self.permissionDenied = permissionDenied
        }
    }

    private nonisolated static func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = DownloadDelegate(progress: progress)
        let configuration = LocalProxy.configuration(for: url)
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            delegate.continuation = continuation
            session.downloadTask(with: url).resume()
        }
    }

    /// Unpacks the download and makes sure it is the app it claims to be, ready to put in place.
    private nonisolated static func prepare(_ zip: URL, release: Release) throws -> URL {
        if let digest = release.digest, digest.hasPrefix("sha256:") {
            let data = try Data(contentsOf: zip, options: .mappedIfSafe)
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard hash == digest.dropFirst("sha256:".count).lowercased() else { throw UpdateError(L("下载的文件不完整或已损坏。")) }
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "idm-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        var prepared = false
        defer { if !prepared { try? FileManager.default.removeItem(at: folder) } }
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]) else { throw UpdateError(L("无法解压下载的文件。")) }
        let apps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let app = apps.first(where: { $0.pathExtension == "app" }), let bundle = Bundle(url: app),
              app.lastPathComponent == "IDM.app", bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.executableURL?.lastPathComponent == "IDM",
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == release.version else {
            throw UpdateError(String(localized: "下载的文件不是 IDM \(release.version)。"))
        }
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) else { throw UpdateError(L("新版本的签名校验未通过。")) }
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        prepared = true
        return app
    }

    /// Moves the running app to the Trash (macOS allows this; the process keeps running), puts the new one in
    /// its place, and leaves a small script to open it once this process has quit. A failed move puts the old app back.
    /// 没有写权限（标准账号、App 属于别的用户）时弹系统授权框，由管理员密码完成替换，不让用户手动替换。
    private static func swapAndRelaunch(with app: URL) throws {
        let target = installTarget(for: Bundle.main.bundleURL)
        let relaunch = {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"",
                                 "idm-update", String(getpid()), target.path]
            try process.run()
        }
        let backupOld: () throws -> URL? = {
            guard FileManager.default.fileExists(atPath: target.path) else { return nil }
            var trashed: NSURL?
            try FileManager.default.trashItem(at: target, resultingItemURL: &trashed)
            guard let backup = trashed as URL? else {
                throw UpdateError(L("旧版已移入废纸篓，但无法确定其位置；请从废纸篓恢复旧版。"))
            }
            return backup
        }
        do {
            guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
                throw UpdateError(String(localized: "没有权限写入「\(target.deletingLastPathComponent().path)」。"), permissionDenied: true)
            }
            try replaceApp(at: target, with: app, backup: backupOld, scheduleRelaunch: relaunch)
        } catch where isPermissionDenied(error) {
            try replaceAsAdministrator(target: target, with: app)
            try relaunch()
        }
    }

    /// 从「下载」等位置直接运行时系统把 App 放在只读的临时路径（App Translocation），替换不了也留不住，改装进「应用程序」。
    nonisolated static func installTarget(for bundle: URL) -> URL {
        guard bundle.path.contains("/AppTranslocation/") else { return bundle }
        return URL(fileURLWithPath: "/Applications", isDirectory: true).appendingPathComponent(bundle.lastPathComponent)
    }

    nonisolated static func isPermissionDenied(_ error: Error) -> Bool {
        if let error = error as? UpdateError { return error.permissionDenied }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain { return [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code) }
        return ns.domain == NSPOSIXErrorDomain && [Int(EPERM), Int(EACCES)].contains(ns.code)
    }

    /// 旧版移进废纸篓再放新版，放不进去就把旧版放回；路径单独加引号，可含空格、中文和单引号。
    nonisolated static func replaceCommand(target: URL, app: URL, backup: URL) -> String {
        let quote = { (path: String) in "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let (t, a, b) = (quote(target.path), quote(app.path), quote(backup.path))
        return "if [ -e \(t) ]; then mv \(t) \(b) || exit 1; fi; mv \(a) \(t) || { [ -e \(b) ] && mv \(b) \(t); exit 1; }"
    }

    private static func replaceAsAdministrator(target: URL, with app: URL) throws {
        let backup = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
            .appendingPathComponent("IDM-旧版-\(AppInfo.version)-\(UUID().uuidString.prefix(8)).app")
        let escape = { (text: String) in text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let command = replaceCommand(target: target, app: app, backup: backup)
        let source = "do shell script \"\(escape(command))\" with prompt \"\(escape(L("IDM 需要授权才能安装新版本。")))\" with administrator privileges"
        var failure: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&failure)
        guard let failure else { return }
        if failure[NSAppleScript.errorNumber] as? Int == -128 { throw UpdateError(L("已取消授权，IDM 没有更改。")) }
        let reason = failure[NSAppleScript.errorMessage] as? String ?? L("未知错误")
        throw UpdateError(String(localized: "授权安装失败：\(reason)"))
    }

    /// 把备份和启动操作作为参数，以便在独立临时目录验证失败回滚。
    nonisolated static func replaceApp(at target: URL, with app: URL, backup: () throws -> URL?,
                                       scheduleRelaunch: () throws -> Void) throws {
        let backup = try backup()
        do {
            try FileManager.default.moveItem(at: app, to: target)
        } catch {
            let failure = error.localizedDescription
            let denied = isPermissionDenied(error)
            if let backup {
                do { try FileManager.default.moveItem(at: backup, to: target) }
                catch { throw UpdateError(L("无法替换应用，且自动恢复旧版失败。请从废纸篓恢复旧版。")) }
            }
            throw UpdateError(String(localized: "无法替换 IDM，旧版已恢复：\(failure)"), permissionDenied: denied)
        }
        do {
            try scheduleRelaunch()
        } catch {
            // 重新启动助手未能启动时，恢复旧版；别报告失败却留下已替换的应用。
            do {
                try FileManager.default.moveItem(at: target, to: app)
                if let backup { try FileManager.default.moveItem(at: backup, to: target) }
            } catch {
                throw UpdateError(L("无法启动更新后的应用，且恢复旧版失败；请检查废纸篓中的旧版和更新文件。"))
            }
            throw UpdateError(L("无法启动更新后的应用，旧版已恢复。"))
        }
    }

    private nonisolated static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    nonisolated static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    private func show(_ release: Release) {
        available = automatic && Self.isNewer(release.version, than: AppInfo.version) ? release : nil
    }

    /// Numeric, part by part: 1.10.0 is newer than 1.9.2. A development build ("开发版") never asks.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        let parse = { (value: String) in value.split(separator: ".").map { Int($0) } }
        let new = parse(candidate), old = parse(current)
        guard !new.contains(nil), !old.contains(nil), !old.isEmpty else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index]! : 0
            let b = index < old.count ? old[index]! : 0
            if a != b { return a > b }
        }
        return false
    }
}

/// Reports download progress and hands back the finished file (moved out of URLSession's temporary spot,
/// which is deleted as soon as the callback returns).
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let progress: @Sendable (Double) -> Void
    var continuation: CheckedContinuation<URL, Error>?

    init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status != 200 {
            continuation?.resume(throwing: UpdateChecker.UpdateError(String(localized: "下载失败（HTTP \(status)）。")))
            continuation = nil
            return
        }
        let kept = FileManager.default.temporaryDirectory.appending(path: "idm-update-\(UUID().uuidString).zip")
        do {
            try FileManager.default.moveItem(at: location, to: kept)
            continuation?.resume(returning: kept)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        continuation?.resume(throwing: UpdateChecker.UpdateError(String(localized: "下载中断：\(error.localizedDescription)")))
        continuation = nil
    }
}
