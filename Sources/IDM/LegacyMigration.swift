import AppKit
import Darwin
import Foundation

/// 在创建下载队列、读取偏好和启动网关之前执行。保留旧目录，整份复制成功后才启用新目录。
enum LegacyMigration {
    static let previousID = "io.github.chenmozhe008.shandian"
    static let bundleID = "io.github.git-qiaozq.idm"
    static let previousFolder = "ShandianDownload"
    static let importedKey = "idmImportedPreferencesV1"

    @MainActor
    static func prepareForLaunch() throws {
        // 单元测试和直接运行 SwiftPM 可执行文件时不接管用户的旧版安装。
        guard Bundle.main.bundleIdentifier == bundleID else { return }
        let target = EngineConfig.supportDir
        let root = target.deletingLastPathComponent()
        let old = root.appendingPathComponent(previousFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let lock = open(root.appendingPathComponent(".idm-migration.lock").path,
                        O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.busy }
        guard NSRunningApplication.runningApplications(withBundleIdentifier: previousID).isEmpty else {
            throw Failure.previousAppRunning
        }

        try importFiles(from: old, to: target, stopEngine: stopPreviousEngine)
        let defaults = UserDefaults.standard
        let current = defaults.persistentDomain(forName: bundleID) ?? [:]
        guard current[importedKey] == nil else { return }
        let previous = defaults.persistentDomain(forName: previousID) ?? [:]
        let merged = preferences(previous: previous, current: current)
        try LoginLaunch.migratePreviousAgent()
        defaults.setPersistentDomain(merged, forName: bundleID)
    }

    static func preferences(previous: [String: Any], current: [String: Any]) -> [String: Any] {
        guard current[importedKey] == nil else { return current }
        // 保留代理、网站名单、语言和继续下载的任务，不能沿用其他仓库的更新地址或下载包。
        let skipped = ["updateLastCheck", "updateLatestRelease", "shandianReleaseHistory"]
        var result = previous.filter { !skipped.contains($0.key) }
        result.merge(current) { _, value in value }
        result[importedKey] = true
        return result
    }

    static func importFiles(from old: URL, to target: URL, stopEngine: (URL) throws -> Void) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) {
            try requireDirectory(target)
            // 已有 IDM 数据永远优先。意外同名目录也不能被当作下载数据写入。
            if fm.fileExists(atPath: target.appendingPathComponent("engine.json").path) ||
                fm.fileExists(atPath: target.appendingPathComponent(".idm-data").path) { return }
            guard try fm.contentsOfDirectory(atPath: target.path).isEmpty else { throw Failure.occupied }
        }
        let staging = target.deletingLastPathComponent().appendingPathComponent(".idm-import-\(UUID())")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        if fm.fileExists(atPath: old.path) {
            try requireDirectory(old)
            for subdir in ["engine", "engine/data", "BrowserExtension"] {
                let item = old.appendingPathComponent(subdir)
                if fm.fileExists(atPath: item.path) { try requireDirectory(item) }
            }
            let config = old.appendingPathComponent("engine.json")
            if fm.fileExists(atPath: config.path) {
                guard try config.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                      let settings = try? JSONDecoder().decode(EngineConfig.Stored.self, from: Data(contentsOf: config)),
                      !settings.token.isEmpty, (1...65535).contains(settings.port) else { throw Failure.invalidConfig }
            }
            try stopEngine(old.appendingPathComponent("engine/gopeed"))
            // 旧内核退出前一直持有 Bolt 数据库的排他锁。即使进程枚举漏报也不复制活库。
            let database = old.appendingPathComponent("engine/data/gopeed.db")
            let fd = open(database.path, O_RDONLY | O_NOFOLLOW)
            guard fd >= 0 || errno == ENOENT else { throw Failure.busy }
            defer { if fd >= 0 { close(fd) } }
            if fd >= 0, flock(fd, LOCK_SH | LOCK_NB) != 0 { throw Failure.busy }
            for source in try fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) {
                try fm.copyItem(at: source, to: staging.appendingPathComponent(source.lastPathComponent))
            }
        }
        try PrivateFile.write(Data(), to: staging.appendingPathComponent(".idm-data"))
        // 同一父目录下原子改名。目标已有内容时 rename 会失败，不会替换已有任务库。
        guard rename(staging.path, target.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func requireDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw Failure.occupied }
    }

    /// 旧版正常退出时会暂停下载但留下后台内核。只通知旧目录内的内核正常关闭，不按进程名批量退出。
    static func stopPreviousEngine(_ executable: URL) throws {
        var attributes = stat()
        if lstat(executable.path, &attributes) != 0 {
            if errno == ENOENT { return }
            throw Failure.busy
        }
        // proc_pidpath 返回物理路径，Foundation 可能把 /private/var 简写成 /var。
        guard attributes.st_mode & S_IFMT == S_IFREG, attributes.st_uid == geteuid(),
              let physical = realpath(executable.path, nil) else { throw Failure.occupied }
        defer { free(physical) }
        let expected = String(cString: physical)
        func matches(_ pid: pid_t) -> Bool {
            var bytes = [UInt8](repeating: 0, count: 4096)
            let length = proc_pidpath(pid, &bytes, 4096)
            return length > 0 && String(decoding: bytes.prefix(Int(length)), as: UTF8.self) == expected
        }
        let size = proc_listallpids(nil, 0)
        guard size > 0 else { throw Failure.busy }
        var pids = [pid_t](repeating: 0, count: Int(size) + 128)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { throw Failure.busy }
        for pid in pids.prefix(Int(count)) where pid > 1 && matches(pid) {
            guard kill(pid, SIGTERM) == 0 || errno == ESRCH else { throw Failure.busy }
            for _ in 0..<100 {
                if !matches(pid) { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            guard !matches(pid) else { throw Failure.busy }
        }
    }

    enum Failure: LocalizedError {
        case previousAppRunning, busy, occupied, invalidConfig
        var errorDescription: String? {
            switch self {
            case .previousAppRunning: L("请先保存任务并退出闪电全能下载，然后重新打开 IDM。")
            case .busy: L("旧版任务库仍在使用中，请稍后重新打开 IDM。")
            case .occupied: L("应用数据目录已被占用，请检查后重试。")
            case .invalidConfig: L("无法读取旧版下载配置，已保留原始数据。")
            }
        }
    }
}
