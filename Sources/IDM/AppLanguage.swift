import AppKit
import Foundation

/// 界面语言。写进本 App 的 AppleLanguages，下次启动生效：系统菜单、表里的文字和格式都跟着变，界面不会中英混排
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, chinese, english
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: L("跟随系统")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }

    /// 当前界面实际用的语言。按翻译表判断，没有英文表时（比如测试）算中文
    nonisolated static var isEnglish: Bool { L("下载") != "下载" }

    private static let key = "AppleLanguages"
    private var codes: [String]? {
        switch self {
        case .system: nil
        case .chinese: ["zh-Hans"]
        case .english: ["en"]
        }
    }

    /// 只读本 App 自己存的值；UserDefaults.object 会读到系统全局语言，分不清用户选过没有
    static var current: AppLanguage {
        guard let domain = Bundle.main.bundleIdentifier,
              let saved = UserDefaults.standard.persistentDomain(forName: domain)?[key] as? [String] else { return .system }
        return allCases.first { $0.codes == saved } ?? .system
    }

    func save() {
        if let codes { UserDefaults.standard.set(codes, forKey: Self.key) }
        else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }

    /// 语言已经保存。取消等待时不打断任务，设置在下一次正常启动时生效。
    @MainActor static func askToReopen(using checker: UpdateChecker) {
        if checker.phase == .waitingForTasks(.language) { checker.cancelWaiting() }
        let alert = NSAlert()
        alert.messageText = L("需要重新打开才能切换语言")
        alert.informativeText = L("语言设置已保存，将在下次打开 IDM 时生效。")
        guard checker.phase == .idle else {
            alert.addButton(withTitle: L("好"))
            alert.runModal()
            return
        }
        let busy = checker.hasBlockingWork()
        if busy { alert.informativeText += "\n" + L("IDM 会等任务完成后再重新打开。等待期间可取消。") }
        alert.addButton(withTitle: busy ? L("任务完成后重新打开") : L("立即重新打开"))
        alert.addButton(withTitle: L("稍后"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        checker.reopenForLanguage(reopen)
    }

    @MainActor private static func reopen() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"",
                             "idm-language", String(getpid()), Bundle.main.bundleURL.path]
        guard (try? process.run()) != nil else { return }
        QuitCoordinator.terminateForRelaunch()
    }
}
