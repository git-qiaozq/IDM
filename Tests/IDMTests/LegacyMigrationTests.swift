import Darwin
import Foundation
import Testing
@testable import IDM

struct LegacyMigrationTests {
    private func withFolders(_ test: (URL, URL) throws -> Void) throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("IDM test \(UUID())")
        let old = temp.appendingPathComponent("ShandianDownload")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        try test(old, temp.appendingPathComponent("IDM"))
    }

    @Test func copyTasksOnceAndRetainOriginals() throws {
        try withFolders { old, target in
            let fm = FileManager.default
            let previous = Data(#"{"token":"example","port":9999}"#.utf8)
            try previous.write(to: old.appendingPathComponent("engine.json"))
            try fm.createDirectory(at: old.appendingPathComponent("engine/data"), withIntermediateDirectories: true)
            let data = Data("sample history".utf8)
            for path in ["engine/data/gopeed.db", "videos.json", "pending.json", "archive-downloads.json", "cloud.json"] {
                try data.write(to: old.appendingPathComponent(path))
            }
            var stops = 0
            try LegacyMigration.importFiles(from: old, to: target) { executable in
                #expect(executable.lastPathComponent == "gopeed")
                stops += 1
            }
            #expect(stops == 1)
            #expect(try Data(contentsOf: target.appendingPathComponent("engine.json")) == previous)
            for path in ["engine/data/gopeed.db", "videos.json", "pending.json", "archive-downloads.json", "cloud.json"] {
                #expect(try Data(contentsOf: target.appendingPathComponent(path)) == data)
            }
            let newer = Data("changed".utf8)
            try newer.write(to: target.appendingPathComponent("videos.json"))
            try LegacyMigration.importFiles(from: old, to: target) { _ in stops += 1 }
            #expect(stops == 1)
            #expect(try Data(contentsOf: target.appendingPathComponent("videos.json")) == newer)
            #expect(try Data(contentsOf: old.appendingPathComponent("videos.json")) == data)
        }
    }

    @Test func lockedDatabaseCannotBeCopied() throws {
        try withFolders { old, target in
            let fm = FileManager.default
            try fm.createDirectory(at: old.appendingPathComponent("engine/data"), withIntermediateDirectories: true)
            let db = old.appendingPathComponent("engine/data/gopeed.db")
            let lock = open(db.path, O_CREAT | O_RDWR, 0o600)
            #expect(lock >= 0)
            defer { close(lock) }
            #expect(flock(lock, LOCK_EX | LOCK_NB) == 0)
            #expect(throws: LegacyMigration.Failure.busy) {
                try LegacyMigration.importFiles(from: old, to: target) { _ in }
            }
            #expect(!fm.fileExists(atPath: target.path))
            #expect(try fm.contentsOfDirectory(atPath: target.deletingLastPathComponent().path) == ["ShandianDownload"])
            #expect(flock(lock, LOCK_UN) == 0)
            try LegacyMigration.importFiles(from: old, to: target) { _ in }
            #expect(fm.fileExists(atPath: target.appendingPathComponent("engine/data/gopeed.db").path))
        }
    }

    @Test func damagedConfigAndUnexpectedTargetAreLeftAlone() throws {
        try withFolders { old, target in
            let fm = FileManager.default
            let invalid = Data("incomplete".utf8)
            try invalid.write(to: old.appendingPathComponent("engine.json"))
            #expect(throws: LegacyMigration.Failure.invalidConfig) {
                try LegacyMigration.importFiles(from: old, to: target) { _ in Issue.record("不可关闭内核") }
            }
            #expect(!fm.fileExists(atPath: target.path))
            #expect(try Data(contentsOf: old.appendingPathComponent("engine.json")) == invalid)
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            try invalid.write(to: target.appendingPathComponent("keep"))
            #expect(throws: LegacyMigration.Failure.occupied) {
                try LegacyMigration.importFiles(from: old, to: target) { _ in }
            }
            #expect(try Data(contentsOf: target.appendingPathComponent("keep")) == invalid)
        }
    }

    @Test func preserveProxyAndVideoDomainsWithoutReimportingOldUpdates() {
        let previous: [String: Any] = [
            ProxyRoute.modeKey: "custom", ProxyRoute.addressKey: "127.0.0.1:7890",
            CustomVideoSites.key: "video.example.org", "resumeOnLaunch": ["example-task"],
            "AppleLanguages": ["en"], "updateLatestRelease": "unrelated", "updateLastCheck": Date(),
            "shandianReleaseHistory": Data(), "updateAutoCheck": false
        ]
        var current = LegacyMigration.preferences(previous: previous, current: ["AppleLanguages": ["zh-Hans"]])
        #expect(current[ProxyRoute.modeKey] as? String == "custom")
        #expect(current[ProxyRoute.addressKey] as? String == "127.0.0.1:7890")
        #expect(current[CustomVideoSites.key] as? String == "video.example.org")
        #expect(current["AppleLanguages"] as? [String] == ["zh-Hans"])
        #expect(current["resumeOnLaunch"] as? [String] == ["example-task"])
        #expect(current["updateAutoCheck"] as? Bool == false)
        for key in ["updateLatestRelease", "updateLastCheck", "shandianReleaseHistory"] {
            #expect(current[key] == nil)
        }
        current.removeValue(forKey: CustomVideoSites.key)
        #expect(LegacyMigration.preferences(previous: previous, current: current)[CustomVideoSites.key] == nil)
    }

    @Test func updateOnlyTheMatchingUnpackedExtension() throws {
        try withFolders { old, target in
            let fm = FileManager.default
            let source = target.deletingLastPathComponent().appendingPathComponent("bundled")
            let prior = old.appendingPathComponent("BrowserExtension")
            let fresh = target.appendingPathComponent("BrowserExtension")
            func fixture(_ dir: URL, key: String, version: String) throws {
                if !fm.fileExists(atPath: dir.path) {
                    try fm.copyItem(at: ExtensionPublisherTests.source, to: dir)
                }
                let path = dir.appendingPathComponent("manifest.json")
                var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any])
                manifest["version"] = version
                manifest["key"] = key
                try JSONSerialization.data(withJSONObject: manifest).write(to: path)
                try Data(version.utf8).write(to: dir.appendingPathComponent("background.js"))
            }
            func installed(_ dir: URL) throws -> String {
                try String(contentsOf: dir.appendingPathComponent("background.js"), encoding: .utf8)
            }
            try fixture(source, key: "same", version: "2")
            try fixture(prior, key: "other", version: "1")
            try BrowserExtension.updateFiles(from: source, support: target)
            #expect(try installed(prior) == "1")
            #expect(try installed(fresh) == "2")
            try fixture(prior, key: "same", version: "1")
            try BrowserExtension.updateFiles(from: source, support: target)
            #expect(try installed(prior) == "2")
            try fixture(source, key: "same", version: "3")
            try BrowserExtension.updateFiles(from: source, support: target)
            #expect(try installed(prior) == "3")
            #expect(try installed(target.appendingPathComponent("BrowserExtension.pre-IDM")) == "1")
        }
    }

    @Test func legacyEngineSymlinkIsNotFollowed() throws {
        try withFolders { old, _ in
            let file = old.appendingPathComponent("gopeed")
            let unrelated = old.appendingPathComponent("unrelated")
            try Data().write(to: unrelated)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: unrelated)
            #expect(throws: LegacyMigration.Failure.occupied) {
                try LegacyMigration.stopPreviousEngine(file)
            }
        }
    }

    @Test func stopOnlyTheExactPreviousEngine() throws {
        try withFolders { old, target in
            let fm = FileManager.default
            // 使用自己编译的空闲进程，避免系统二进制复制到临时目录后签名失效。
            let stub = old.appendingPathComponent("stub")
            let code = old.appendingPathComponent("stub.c")
            try "#include <unistd.h>\nint main(void) { sleep(15); return 0; }\n".write(to: code, atomically: true, encoding: .utf8)
            let compiler = Process()
            compiler.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
            compiler.arguments = [code.path, "-o", stub.path]
            try compiler.run()
            compiler.waitUntilExit()
            try #require(compiler.terminationStatus == 0)
            func start(_ root: URL) throws -> Process {
                let dir = root.appendingPathComponent("engine")
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let executable = dir.appendingPathComponent("gopeed")
                try fm.copyItem(at: stub, to: executable)
                let proc = Process()
                proc.executableURL = executable
                try proc.run()
                return proc
            }
            let previous = try start(old)
            defer { if previous.isRunning { previous.terminate() } }
            let other = try start(target)
            defer { if other.isRunning { other.terminate() } }
            try LegacyMigration.stopPreviousEngine(old.appendingPathComponent("engine/gopeed"))
            previous.waitUntilExit()
            #expect(previous.terminationReason == .uncaughtSignal)
            #expect(previous.terminationStatus == SIGTERM)
            #expect(other.isRunning)
        }
    }

    @Test func migrateLoginItemOnlyIfPreviouslyEnabled() throws {
        try withFolders { old, _ in
            let fm = FileManager.default
            let app = URL(fileURLWithPath: "/Applications/IDM.app")
            let label = LegacyMigration.previousID + ".login"
            let from = old.appendingPathComponent(label + ".plist")
            let to = old.appendingPathComponent(LegacyMigration.bundleID + ".login.plist")
            try LoginLaunch.migratePreviousAgent(at: to, app: app)
            #expect(!fm.fileExists(atPath: to.path))
            let config: [String: Any] = [
                "Label": label, "RunAtLoad": true,
                "ProgramArguments": ["/bin/sh", "-c", LoginLaunch.script, "shandian-login",
                                     "/Applications/闪电全能下载.app", from.path]
            ]
            let bytes = try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
            try bytes.write(to: from)
            try LoginLaunch.migratePreviousAgent(at: to, app: app)
            try LoginLaunch.migratePreviousAgent(at: to, app: app)
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: to), format: nil) as? [String: Any]
            #expect(plist?["Label"] as? String == "io.github.git-qiaozq.idm.login")
            #expect((plist?["ProgramArguments"] as? [String])?.suffix(2) == [app.path, to.path])
            #expect(!fm.fileExists(atPath: from.path))
            let backup = try #require(fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.contains(".backup-") })
            #expect(try Data(contentsOf: backup) == bytes)
        }
    }

    @Test func newAndPreviousLinksAreRecognized() {
        for scheme in ["idm", "IDM", "shandian"] {
            #expect(AppDelegate.isApplicationURL(URL(string: "\(scheme)://open")!))
            #expect(AppDelegate.isApplicationURL(URL(string: "\(scheme)://add?url=https%3A%2F%2Fexample.org")!))
        }
        #expect(!AppDelegate.isApplicationURL(URL(string: "https://example.org/")!))
    }
}
