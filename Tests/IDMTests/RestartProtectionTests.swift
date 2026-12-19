import Foundation
import Testing
@testable import IDM

@MainActor
struct RestartProtectionTests {
    @MainActor
    private final class Probe {
        var busy = false
        var startDuringDownload = false
        var downloads = 0
        var swaps = 0
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("idm-update-" + UUID().uuidString)
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("idm-update-" + UUID().uuidString + ".zip")
        let release = UpdateChecker.releaseFromPage(URL(string: "https://github.com/git-qiaozq/IDM/releases/tag/v9.0.0")!)!

        func checker(channel: UpdateChecker.Channel = .publicRelease) -> UpdateChecker {
            let zip = zip, app = temp.appendingPathComponent("IDM.app")
            let services = UpdateChecker.Delivery(download: { [self] url, _ in
                await MainActor.run {
                    #expect(url == self.release.asset)
                    self.downloads += 1
                    if self.startDuringDownload { self.busy = true }
                }
                try Data("test archive".utf8).write(to: zip)
                return zip
            }, prepare: { archive, _ in
                #expect(archive == zip)
                try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
                return app
            }, replaceAndReopen: { [self] folder in
                #expect(!busy)
                #expect(folder == app)
                swaps += 1
            })
            let checker = UpdateChecker(channel: channel, delivery: services)
            checker.hasBlockingWork = { self.busy }
            return checker
        }
        func clean() {
            try? FileManager.default.removeItem(at: zip)
            try? FileManager.default.removeItem(at: temp)
        }
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(condition())
    }

    @Test func releaseChannelUsesLocalHelperMetadataWithoutChangingTheReleaseVersion() throws {
        let fm = FileManager.default
        for dev in [false, true] {
            for receipt in [false, true] {
                for helper in [false, true] {
                    let app = fm.temporaryDirectory.appendingPathComponent("\(UUID()).app")
                    let macOS = app.appendingPathComponent("Contents/MacOS")
                    try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
                    defer { try? fm.removeItem(at: app) }
                    var info = ["CFBundleIdentifier": "org.example.\(UUID())", "CFBundlePackageType": "APPL",
                                "SDDevBuild": dev ? "1" : "0", "CFBundleShortVersionString": "1.1.0"]
                    if receipt { info["IDMSubtitleHelperSHA256"] = String(repeating: "a", count: 64) }
                    if helper { try Data("test".utf8).write(to: macOS.appendingPathComponent("idm-subtitle-keychain")) }
                    let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                    try plist.write(to: app.appendingPathComponent("Contents/Info.plist"))
                    let bundle = try #require(Bundle(url: app))
                    let channel = UpdateChecker.Channel.detect(in: bundle)
                    let expected: UpdateChecker.Channel = dev ? .development : (receipt || helper ? .localRelease : .publicRelease)
                    #expect(channel == expected)
                    #expect((channel.guidance == nil) == (expected == .publicRelease))
                    #expect(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == "1.1.0")
                    #expect(bundle.object(forInfoDictionaryKey: "SDDevBuild") as? String == (dev ? "1" : "0"))
                }
            }
        }
        #expect(UpdateChecker.localUpgradeGuide.host == "github.com")
        #expect(UpdateChecker.localUpgradeGuide.path == "/git-qiaozq/IDM/blob/main/CUSTOM.md")
        #expect(UpdateChecker.localUpgradeGuide.fragment(percentEncoded: false) == "字幕钥匙串与本机签名")
    }

    @Test func developmentAndLocalReleaseNeverDownloadOrReplaceTheApp() async throws {
        for channel in [UpdateChecker.Channel.development, .localRelease] {
            let probe = Probe()
            defer { probe.clean() }
            let checker = probe.checker(channel: channel)
            #expect(!checker.allowsInstallation)
            for busy in [false, true] {
                probe.busy = busy
                checker.install(probe.release)
                await Task.yield()
                #expect(checker.phase == .idle)
                #expect(probe.downloads == 0 && probe.swaps == 0)
            }
        }
    }

    @Test func activeJobsPreventUpdatingAndPausedOrCompletedJobsDoNot() {
        func job(_ state: Item.Status) -> Item {
            Item(id: UUID().uuidString, source: .video(UUID()), title: "Demo", rawTitle: "Demo",
                 origin: "Test", category: .video, status: state, downloaded: 80, total: 100,
                 speed: 0, createdAt: Date(), linkKey: "https://example.org/test")
        }
        for row in [job(.running), job(.waiting), job(.resolving(.now))] {
            let store = DownloadStore(previewItems: [row])
            #expect(store.updates.hasBlockingWork())
        }
        for kind in [Item.LocalProcessing.Kind.transcribing, .translating, .exporting] {
            var row = job(.done)
            row.localProcessing = .init(label: "Demo", detail: nil, progress: 0.5, kind: kind)
            let store = DownloadStore(previewItems: [row])
            #expect(store.updates.hasBlockingWork())
        }
        let idle = DownloadStore(previewItems: [job(.paused),job(.failed("Error")),job(.done)])
        #expect(!idle.updates.hasBlockingWork())
    }

    @Test func cancelBeforeDownloadKeepsTasksAndAllowsExactlyOneRetry() async throws {
        let probe = Probe()
        defer { probe.clean() }
        let checker = probe.checker()
        probe.busy = true
        checker.install(probe.release)
        #expect(checker.phase == .waitingForTasks(.update))
        checker.cancelWaiting()
        #expect(checker.phase == .idle)
        #expect(probe.downloads == 0)
        checker.install(probe.release)
        checker.install(probe.release)
        probe.busy = false
        try await until { probe.swaps == 1 }
        #expect(probe.downloads == 1)
        #expect(!FileManager.default.fileExists(atPath: probe.zip.path))
    }

    @Test(arguments: [true, false])
    func newWorkDuringDownloadIsCheckedAgainBeforeReplacement(cancel: Bool) async throws {
        let probe = Probe()
        defer { probe.clean() }
        let checker = probe.checker()
        probe.startDuringDownload = true
        checker.install(probe.release)
        try await until { checker.phase == .waitingForTasks(.update) }
        #expect(probe.swaps == 0)
        #expect(FileManager.default.fileExists(atPath: probe.temp.path))
        #expect(!FileManager.default.fileExists(atPath: probe.zip.path))
        if cancel {
            checker.cancelWaiting()
            #expect(checker.phase == .idle)
            #expect(!FileManager.default.fileExists(atPath: probe.temp.path))
            probe.busy = false
            try await Task.sleep(for: .milliseconds(350))
            #expect(probe.swaps == 0)
        } else {
            probe.busy = false
            try await until { probe.swaps == 1 }
        }
        #expect(probe.downloads == 1)
    }

    @Test func languageAndUpdateShareOneCancellableWait() async throws {
        let probe = Probe()
        defer { probe.clean() }
        let checker = probe.checker()
        var reopens = 0
        probe.busy = true
        checker.reopenForLanguage { reopens += 1 }
        #expect(checker.phase == .waitingForTasks(.language))
        checker.install(probe.release)
        #expect(checker.phase == .waitingForTasks(.language))
        checker.cancelWaiting()
        probe.busy = false
        try await Task.sleep(for: .milliseconds(350))
        #expect(reopens == 0 && probe.downloads == 0)
        probe.busy = true
        checker.reopenForLanguage { reopens += 1 }
        probe.busy = false
        try await until { reopens == 1 }
        #expect(checker.phase == .idle)
        checker.reopenForLanguage { reopens += 1 }
        #expect(reopens == 2)
    }
}
