import Foundation
import ServiceManagement

/// 登录时自动打开。不用 SMAppService：它要求 Apple 开发者身份，发布包在同类接口下会被系统杀掉（小清 2026-11-05 实测）。
/// 写一个普通的用户级 LaunchAgent，由系统下次登录时加载；App 不在了任务自己清除
enum LoginLaunch {
    private static let label = LegacyMigration.bundleID + ".login"
    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static let script = #"[ -d "$1" ] && exec /usr/bin/open -g "$1"; rm -f "$2""#

    static func plist(app: String, file: String) -> [String: Any] {
        ["Label": label, "ProgramArguments": ["/bin/sh", "-c", script, "idm-login", app, file],
         "RunAtLoad": true, "LimitLoadToSessionType": "Aqua"]
    }

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: file.path) }

    static func set(_ on: Bool) throws {
        guard on else {
            if isEnabled { try FileManager.default.removeItem(at: file) }
            return
        }
        try writeAgent(file, app: Bundle.main.bundleURL)
    }

    private static func writeAgent(_ path: URL, app: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: plist(app: app.path, file: path.path),
                                                       format: .xml, options: 0)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: path, options: .atomic)
    }

    /// 只接管旧版生成的登录项。新项写入成功后再备份旧文件，保留用户原来的选择。
    static func migratePreviousAgent(at target: URL = file, app: URL = Bundle.main.bundleURL) throws {
        let oldLabel = LegacyMigration.previousID + ".login"
        let oldFile = target.deletingLastPathComponent().appendingPathComponent(oldLabel + ".plist")
        guard FileManager.default.fileExists(atPath: oldFile.path),
              let data = try? Data(contentsOf: oldFile),
              let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              record["Label"] as? String == oldLabel,
              let args = record["ProgramArguments"] as? [String], args.count == 6,
              args[3] == "shandian-login", args[4].hasSuffix("/闪电全能下载.app"),
              args[5] == oldFile.path else { return }
        if !FileManager.default.fileExists(atPath: target.path) { try writeAgent(target, app: app) }
        try FileManager.default.moveItem(at: oldFile, to: oldFile.appendingPathExtension("backup-\(UUID())"))
    }

    /// 启动时调用：接过旧版用 SMAppService 打开的设置；App 换了位置就更新路径
    static func migrate() {
        let old = SMAppService.mainApp
        if old.status == .enabled {
            try? old.unregister()
            try? set(true)
        } else if isEnabled {
            try? set(true)
        }
    }
}
