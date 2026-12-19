import Foundation
import Testing
@testable import IDM

struct CompletedFileActionTests {
    @Test func mediaAndDocumentsOpenDirectly() {
        let samples = [
            "/tmp/movie.mp4",
            "/tmp/song.FLAC",
            "/tmp/photo.png",
            "/tmp/manual.pdf",
            "/tmp/notes.md",
            "/tmp/report.docx"
        ]
        for path in samples {
            #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: path)) == .openDefault)
        }
    }

    @Test func installersAndDiskImagesKeepTheirDefaultAction() {
        let samples = [
            ("/tmp/App-1.0.dmg", false),
            ("/tmp/Tool.DMG", false),
            ("/tmp/Installer.pkg", true),
            ("/tmp/Suite.mpkg", true),
            ("/tmp/System.iso", false)
        ]
        for (path, isDir) in samples {
            #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: path, isDirectory: isDir)) == .openDefault)
        }
    }

    @Test func archivesRevealInFinder() {
        let samples = [
            "/tmp/release.zip",
            "/tmp/pack.RAR",
            "/tmp/backup.7z",
            "/tmp/source.tar.gz",
            "/tmp/bundle.tgz"
        ]
        for path in samples {
            #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: path)) == .revealInFinder)
        }
    }

    @Test func scriptsAndExecutablesRevealInFinderInsteadOfRunning() {
        let samples = [
            "/tmp/install.sh",
            "/tmp/run.command",
            "/tmp/script.py", "/tmp/job.ZSH", "/tmp/message.scpt",
            "/tmp/tool.jar",
            "/tmp/profile.mobileconfig"
        ]
        for path in samples {
            #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: path)) == .revealInFinder)
        }
    }

    @Test func foldersAndAppBundlesKeepDefaultAction() {
        #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: "/tmp/MyFolder")) == .openDefault)
        #expect(CompletedFileAction.mode(for: URL(fileURLWithPath: "/tmp/Demo.app")) == .openDefault)
        #expect(CompletedFileAction.mode(for: nil) == .revealInFinder)
    }

    @Test func executableWithoutExtensionAndDisguisedSymlinkAreRevealed() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let tool = folder.appendingPathComponent("tool")
        try Data().write(to: tool)
        #expect(CompletedFileAction.resolvedMode(for: tool) == .openDefault)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        #expect(CompletedFileAction.resolvedMode(for: tool) == .revealInFinder)
        #expect(CompletedFileAction.resolvedMode(for: folder) == .openDefault)
        let script = folder.appendingPathComponent("sample.command")
        try Data().write(to: script)
        let alias = folder.appendingPathComponent("sample.txt")
        try fm.createSymbolicLink(at: alias, withDestinationURL: script)
        #expect(CompletedFileAction.resolvedMode(for: alias) == .revealInFinder)
    }
}
