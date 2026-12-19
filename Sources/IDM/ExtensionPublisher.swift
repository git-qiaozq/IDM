import Foundation
import CryptoKit
import Darwin

/// 浏览器只认固定目录。先完整暂存，再在同一父目录下原子交换，绝不逐文件覆盖正在使用的目录。
final class ExtensionPublisher: @unchecked Sendable {
    enum Failure: Error { case invalid, raced, cannotSwap, cannotRestore }
    enum Outcome: Equatable { case unchanged, installed, replaced }
    enum Checkpoint { case staged, switched }

    private let lock = NSLock()
    private var published = ""
    var publishedVersion: String { lock.withLock { published } }

    private struct Tree: Equatable {
        let version: String
        let key: String
        let hashes: [String: SHA256.Digest]
    }

    /// 只接受正常文件；任何缺项、空文件、链接、越界引用或不合法的扩展描述都中止此次更新。
    private static func inventory(_ root: URL, installed: Bool = false) throws -> Tree {
        let fm = FileManager.default
        var hashes: [String: SHA256.Digest] = [:]
        var bytes: UInt64 = 0
        func visit(_ file: URL, _ key: String, _ depth: Int) throws {
            let info = try fm.attributesOfItem(atPath: file.path)
            guard depth < 10, hashes.count < 1024 else { throw Failure.invalid }
            switch info[.type] as? FileAttributeType {
            case .typeDirectory:
                for child in try fm.contentsOfDirectory(at: file, includingPropertiesForKeys: nil) {
                    let name = child.lastPathComponent
                    // Chrome 会自行写 _metadata；它不是扩展源文件，不应每次启动都触发替换。
                    if name == ".DS_Store" || (depth == 0 && installed && name == "_metadata") {
                        let type = try fm.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType
                        guard type == (name == ".DS_Store" ? .typeRegular : .typeDirectory) else { throw Failure.invalid }
                        continue
                    }
                    try visit(child, key.isEmpty ? name : key + "/" + name, depth + 1)
                }
            case .typeRegular:
                guard !key.isEmpty, let size = (info[.size] as? NSNumber)?.uint64Value,
                      size > 0, size <= 16 << 20 else { throw Failure.invalid }
                bytes += size
                guard bytes <= 64 << 20 else { throw Failure.invalid }
                hashes[key] = SHA256.hash(data: try Data(contentsOf: file))
            default: throw Failure.invalid
            }
        }
        try visit(root, "", 0)
        struct Manifest: Decodable {
            struct Background: Decodable { var service_worker: String }
            struct Action: Decodable { var default_popup: String; var default_icon: [String: String] }
            struct Script: Decodable { var js: [String]; var css: [String]? }
            var manifest_version: Int
            var version, default_locale, key: String
            var background: Background
            var action: Action
            var icons: [String: String]
            var content_scripts: [Script]
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
        let parts = manifest.version.split(separator: ".", omittingEmptySubsequences: false)
        guard manifest.manifest_version == 3, !manifest.key.isEmpty,
              !manifest.content_scripts.isEmpty, !manifest.icons.isEmpty, !manifest.action.default_icon.isEmpty,
              (1...4).contains(parts.count), parts.allSatisfy({ UInt16($0).map { String($0) } == String($0) }),
              parts.contains(where: { $0 != "0" }) else { throw Failure.invalid }
        // 除清单引用还需核对通过 popup 和后台脚本间接载入的文件。
        var required = ["manifest.json", manifest.background.service_worker, manifest.action.default_popup,
                        "_locales/\(manifest.default_locale)/messages.json", "_locales/zh_CN/messages.json",
                        "popup.js", "i18n.js", "zip-pack.js", "batch-ui.js", "facebook-media.js", "custom-buttons.js", "video-detection.js",
                        "network-capture.js", "qingque-media.js", "ali.js", "quark.js", "wechat-channel.js", "welcome.html"]
        required += Array(manifest.icons.values) + Array(manifest.action.default_icon.values)
        required += manifest.content_scripts.flatMap { $0.js + ($0.css ?? []) }
        guard required.allSatisfy({ !$0.isEmpty && hashes[$0] != nil }) else { throw Failure.invalid }
        for locale in Set([manifest.default_locale, "zh_CN"]) {
            let messages = root.appendingPathComponent("_locales/\(locale)/messages.json")
            guard let entries = try JSONSerialization.jsonObject(with: Data(contentsOf: messages)) as? [String: Any],
                  !entries.isEmpty else { throw Failure.invalid }
        }
        return Tree(version: manifest.version, key: manifest.key, hashes: hashes)
    }

    /// 不覆盖其他扩展，也不把外来文件或链接当作旧扩展一起删除。
    private static func ensureManaged(_ directory: URL, expected: Tree, prefix: String = "") throws {
        let fm = FileManager.default
        for file in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let key = prefix + file.lastPathComponent
            let attributes = try fm.attributesOfItem(atPath: file.path)
            guard attributes[.immutable] as? Bool != true else { throw Failure.invalid }
            let type = attributes[.type] as? FileAttributeType
            if type == .typeRegular && (expected.hashes[key] != nil || file.lastPathComponent == ".DS_Store") { continue }
            if type == .typeDirectory && key == "_metadata" { continue }
            guard type == .typeDirectory, expected.hashes.keys.contains(where: { $0.hasPrefix(key + "/") })
            else { throw Failure.invalid }
            try ensureManaged(file, expected: expected, prefix: key + "/")
        }
    }

    private struct Change {
        let destination: URL
        let staged: URL
        let replacing: Bool

        func switchDirectories(restore: Bool = false) -> Bool {
            if replacing {
                return renamex_np(staged.path, destination.path, UInt32(RENAME_SWAP)) == 0
            }
            let (from, to) = restore ? (destination, staged) : (staged, destination)
            return renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0
        }
    }

    private static func safeDirectory(_ url: URL) -> Bool {
        url.resolvingSymlinksInPath().path == url.standardizedFileURL.path &&
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory
    }

    private static func key(in folder: URL) throws -> String {
        let manifest = folder.appendingPathComponent("manifest.json")
        guard try FileManager.default.attributesOfItem(atPath: manifest.path)[.type] as? FileAttributeType == .typeRegular,
              let info = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any],
              let key = info["key"] as? String, !key.isEmpty else { throw Failure.invalid }
        return key
    }

    private static func validateExisting(_ folder: URL, expected: Tree) throws {
        guard safeDirectory(folder) else { throw Failure.invalid }
        try ensureManaged(folder, expected: expected)
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) {
            guard try key(in: folder) == expected.key else { throw Failure.invalid }
        }
    }

    /// 只为匹配的旧版目录做一次备份。复制失败时不留下看似完整的备份。
    private static func backupLegacy(_ folder: URL, in support: URL) throws {
        let fm = FileManager.default
        let backup = support.appendingPathComponent("BrowserExtension.pre-IDM")
        if fm.fileExists(atPath: backup.path) {
            guard safeDirectory(backup) else { throw Failure.invalid }
            return
        }
        let temp = support.appendingPathComponent(".extension-backup-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        try fm.copyItem(at: folder, to: temp)
        guard renamex_np(temp.path, backup.path, UInt32(RENAME_EXCL)) == 0 else { throw Failure.cannotSwap }
    }

    /// 各目录在自己的父目录中暂存。任一处失败时逆序回滚，全部验证完毕才报告新版本。
    @discardableResult
    func publish(from source: URL, to destination: URL, legacy: URL? = nil,
                 probe: ((Checkpoint, URL) throws -> Void)? = nil) throws -> Outcome {
        try lock.withLock {
            published = ""
            let fm = FileManager.default
            guard Self.safeDirectory(source) else { throw Failure.invalid }
            let expected = try Self.inventory(source)
            let support = destination.deletingLastPathComponent()
            guard support.resolvingSymlinksInPath().path == support.standardizedFileURL.path else { throw Failure.invalid }
            try fm.createDirectory(at: support, withIntermediateDirectories: true)

            var destinations = [destination]
            if let legacy, Self.safeDirectory(legacy), (try? Self.key(in: legacy)) == expected.key {
                destinations.append(legacy)
            }

            var changes: [Change] = []
            var retained = Set<URL>()
            defer {
                for change in changes where !retained.contains(change.staged) {
                    try? fm.removeItem(at: change.staged)
                }
            }
            for target in destinations {
                guard target.standardizedFileURL.path != source.standardizedFileURL.path else { throw Failure.invalid }
                let exists = fm.fileExists(atPath: target.path)
                if exists {
                    guard Self.safeDirectory(target) else { throw Failure.invalid }
                    if (try? Self.inventory(target, installed: true)) == expected { continue }
                    try Self.validateExisting(target, expected: expected)
                    if target == legacy { try Self.backupLegacy(target, in: support) }
                }
                let staged = target.deletingLastPathComponent().appendingPathComponent(".extension-stage-" + UUID().uuidString)
                changes.append(Change(destination: target, staged: staged, replacing: exists))
                try fm.copyItem(at: source, to: staged)
                try probe?(.staged, staged)
                guard try Self.inventory(staged) == expected else { throw Failure.raced }
            }

            var switched = 0
            do {
                for change in changes {
                    guard Self.safeDirectory(change.destination.deletingLastPathComponent()),
                          change.switchDirectories() else { throw Failure.cannotSwap }
                    switched += 1
                    if change.replacing {
                        // 暂存期间可能有其他写入者。交换后复核原目录，避免误删用户文件。
                        try Self.validateExisting(change.staged, expected: expected)
                    }
                    try probe?(.switched, change.destination)
                }
                for target in destinations {
                    guard try Self.inventory(target, installed: true) == expected else { throw Failure.raced }
                }
            } catch {
                for change in changes.prefix(switched).reversed() where !change.switchDirectories(restore: true) {
                    // 回滚失败时保留旧目录供人工恢复。
                    retained.insert(change.staged)
                }
                if !retained.isEmpty { throw Failure.cannotRestore }
                throw error
            }
            published = expected.version
            if changes.isEmpty { return .unchanged }
            return changes.contains(where: \.replacing) ? .replaced : .installed
        }
    }
}
