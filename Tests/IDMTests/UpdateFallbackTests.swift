import Foundation
import Testing
@testable import IDM

struct UpdateFallbackTests {
    @Test func atomFeedParsesAndSortsOfficialMacVersionsOnly() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry><link href="https://github.com/git-qiaozq/IDM/releases/tag/v0.22.2"/></entry>
          <entry><link href="https://github.com/git-qiaozq/IDM/releases/tag/v0.22.10"/></entry>
          <entry><link href="https://github.com/git-qiaozq/IDM/releases/tag/v0.23.0-beta"/></entry>
          <entry><link href="https://github.com/git-qiaozq/IDM/releases/tag/v0.23.0-rc1"/></entry>
          <entry><link href="https://github.com/git-qiaozq/IDM/releases/tag/v0.22.6"/></entry>
        </feed>
        """
        #expect(UpdateChecker.parseAtomVersions(Data(xml.utf8)) == ["0.22.10", "0.22.6", "0.22.2"])
        #expect(UpdateChecker.parseAtomVersions(Data("<feed><entry></entry>".utf8)).isEmpty)
    }

    @Test func onlyAcceptsOfficialVersionedReleasePage() {
        let page = URL(string: "https://github.com/git-qiaozq/IDM/releases/tag/v0.18.21")!
        #expect(UpdateChecker.releaseFromPage(page)?.version == "0.18.21")
        let chip = UpdateChecker.isAppleSilicon ? "AppleSilicon" : "Intel"
        #expect(UpdateChecker.releaseFromPage(page)?.asset?.absoluteString
                == "https://github.com/git-qiaozq/IDM/releases/download/v0.18.21/IDM-0.18.21-\(chip).zip")
        #expect(UpdateChecker.releaseFromPage(URL(string: "https://example.com/git-qiaozq/IDM/releases/tag/v0.18.21")!) == nil)
    }

    @Test func fallbackCacheIsNotUsedAfterNetworkRecovers() throws {
        let page = URL(string: "https://github.com/git-qiaozq/IDM/releases/tag/v0.18.21")!
        let fallback = UpdateChecker.Release(version: "0.18.21", page: page, asset: nil, digest: nil, notes: [])
        #expect(UpdateChecker.usableCachedRelease(try JSONEncoder().encode(fallback)) == nil)

        let asset = try #require(UpdateChecker.releaseFromPage(page)?.asset)
        let complete = UpdateChecker.Release(version: fallback.version, page: page, asset: asset, digest: "sha256:abc", notes: [])
        #expect(UpdateChecker.usableCachedRelease(try JSONEncoder().encode(complete)) == complete)
        #expect(UpdateChecker.usableCachedRelease(Data("invalid".utf8)) == nil)
    }

    @Test func onlyIDMPackagesAndPagesAreAccepted() throws {
        let upstream = URL(string: "https://github.com/chenmozhe008/shandian-download/releases/tag/v9.9.9")!
        #expect(UpdateChecker.releaseFromPage(upstream) == nil)
        let page = AppInfo.releases.appendingPathComponent("tag/v9.9.9")
        let asset = try #require(UpdateChecker.releaseFromPage(page)?.asset)
        func parse(_ page: URL, _ url: URL) throws -> UpdateChecker.Release? {
            let sample: [String: Any] = ["tag_name": "v9.9.9", "html_url": page.absoluteString,
                "assets": [["name": asset.lastPathComponent, "browser_download_url": url.absoluteString]]]
            return UpdateChecker.parse(try JSONSerialization.data(withJSONObject: sample))
        }
        #expect(try parse(page, asset)?.asset == asset)
        #expect(try parse(upstream, asset) == nil)
        #expect(try parse(page, upstream)?.asset == nil)
        let stale = UpdateChecker.Release(version: "9.9.9", page: upstream, asset: asset, digest: nil, notes: [])
        #expect(UpdateChecker.usableCachedRelease(try JSONEncoder().encode(stale)) == nil)
    }

    @Test func translocatedAppInstallsIntoApplications() {
        let moved = URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/IDM.app")
        #expect(UpdateChecker.installTarget(for: moved).path == "/Applications/IDM.app")
        let normal = URL(fileURLWithPath: "/Applications/IDM.app")
        #expect(UpdateChecker.installTarget(for: normal) == normal)
    }

    @Test func permissionErrorsTriggerAdministratorInstall() {
        #expect(UpdateChecker.isPermissionDenied(CocoaError(.fileWriteNoPermission)))
        #expect(UpdateChecker.isPermissionDenied(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))))
        #expect(UpdateChecker.isPermissionDenied(UpdateChecker.UpdateError("x", permissionDenied: true)))
        #expect(!UpdateChecker.isPermissionDenied(UpdateChecker.UpdateError("x")))
        #expect(!UpdateChecker.isPermissionDenied(CocoaError(.fileNoSuchFile)))
    }

    private func runReplace(_ command: String) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        try process.run(); process.waitUntilExit()
        return process.terminationStatus
    }

    @Test func administratorCommandHandlesSpecialPathsAndRestoresOnFailure() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IDM update's test-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("IDM Test.app")
        let new = folder.appendingPathComponent("new's.app")
        let backup = folder.appendingPathComponent("旧版 backup.app")
        try Data("old".utf8).write(to: target)
        try Data("new".utf8).write(to: new)
        #expect(try runReplace(UpdateChecker.replaceCommand(target: target, app: new, backup: backup)) == 0)
        #expect(try Data(contentsOf: target) == Data("new".utf8))
        #expect(try Data(contentsOf: backup) == Data("old".utf8))

        try FileManager.default.removeItem(at: backup)
        let missing = folder.appendingPathComponent("missing.app")
        #expect(try runReplace(UpdateChecker.replaceCommand(target: target, app: missing, backup: backup)) != 0)
        #expect(try Data(contentsOf: target) == Data("new".utf8))
        #expect(!FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func failedReplacementRestoresOldApp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("idm-update-test-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = folder.appendingPathComponent("old.app")
        let backup = folder.appendingPathComponent("backup.app")
        let missing = folder.appendingPathComponent("missing.app")
        try Data("old".utf8).write(to: old)
        #expect(throws: (any Error).self) {
            try UpdateChecker.replaceApp(at: old, with: missing, backup: {
                try FileManager.default.moveItem(at: old, to: backup); return backup
            }, scheduleRelaunch: {})
        }
        #expect(try Data(contentsOf: old) == Data("old".utf8))
        #expect(!FileManager.default.fileExists(atPath: backup.path))
    }

    @Test func successfulReplacementKeepsBackupAndSchedulesRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("idm-update-test-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("old.app")
        let new = folder.appendingPathComponent("new.app")
        let backup = folder.appendingPathComponent("backup.app")
        try Data("old".utf8).write(to: target)
        try Data("new".utf8).write(to: new)
        var scheduled = false
        try UpdateChecker.replaceApp(at: target, with: new, backup: {
            try FileManager.default.moveItem(at: target, to: backup); return backup
        }, scheduleRelaunch: { scheduled = true })
        #expect(scheduled)
        #expect(try Data(contentsOf: target) == Data("new".utf8))
        #expect(try Data(contentsOf: backup) == Data("old".utf8))
    }

    @Test func failedRelaunchRestoresOldAndKeepsNewForRetry() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("idm-update-test-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = folder.appendingPathComponent("old.app")
        let new = folder.appendingPathComponent("new.app")
        let backup = folder.appendingPathComponent("backup.app")
        try Data("old".utf8).write(to: old)
        try Data("new".utf8).write(to: new)
        #expect(throws: (any Error).self) {
            try UpdateChecker.replaceApp(at: old, with: new, backup: {
                try FileManager.default.moveItem(at: old, to: backup); return backup
            }, scheduleRelaunch: { throw UpdateChecker.UpdateError("test") })
        }
        #expect(try Data(contentsOf: old) == Data("old".utf8))
        #expect(try Data(contentsOf: new) == Data("new".utf8))
    }
}
