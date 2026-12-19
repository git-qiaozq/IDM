import Foundation
import Testing
@testable import IDM

struct ExtensionPublisherTests {
    static let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("browser-extension")
    private let fm = FileManager.default

    private func fixture(_ body: (ExtensionPublisher, URL, URL, URL) throws -> Void) throws {
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let bundled = root.appendingPathComponent("bundled")
        let current = root.appendingPathComponent("IDM/BrowserExtension")
        let legacy = root.appendingPathComponent("ShandianDownload/BrowserExtension")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.copyItem(at: Self.source, to: bundled)
        for path in [current, legacy] {
            try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: bundled, to: path)
            let manifest = path.appendingPathComponent("manifest.json")
            var info = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [String: Any])
            info["version"] = "1.0.0"
            try JSONSerialization.data(withJSONObject: info).write(to: manifest)
            try Data("original".utf8).write(to: path.appendingPathComponent("background.js"))
        }
        try body(ExtensionPublisher(), bundled, current, legacy)
        for path in [current, legacy] {
            let names = try fm.contentsOfDirectory(atPath: path.deletingLastPathComponent().path)
            #expect(!names.contains { $0.hasPrefix(".extension-") })
        }
    }

    private func checkOriginal(_ dir: URL) throws {
        let data = try Data(contentsOf: dir.appendingPathComponent("manifest.json"))
        let info = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let script = try Data(contentsOf: dir.appendingPathComponent("background.js"))
        #expect(info["version"] as? String == "1.0.0")
        #expect(script == Data("original".utf8))
    }

    @Test func replacesBothFoldersOnceAndReportsOnlyTheInstalledVersion() throws {
        try fixture { publisher, source, current, legacy in
            let backup = current.deletingLastPathComponent().appendingPathComponent("BrowserExtension.pre-IDM")
            #expect(try publisher.publish(from: source, to: current, legacy: legacy) == .replaced)
            try checkOriginal(backup)
            #expect(!publisher.publishedVersion.isEmpty)
            for dir in [current, legacy] {
                #expect(fm.contentsEqual(atPath: dir.path, andPath: source.path))
            }
            let metadata = current.appendingPathComponent("_metadata")
            try fm.createDirectory(at: metadata, withIntermediateDirectories: false)
            try Data("Chrome".utf8).write(to: metadata.appendingPathComponent("verification"))
            #expect(try publisher.publish(from: source, to: current, legacy: legacy) == .unchanged)
            #expect(fm.fileExists(atPath: metadata.appendingPathComponent("verification").path))
            try checkOriginal(backup)
            try fm.removeItem(at: source.appendingPathComponent("custom-buttons.js"))
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current) }
            #expect(publisher.publishedVersion.isEmpty)
            #expect(fm.fileExists(atPath: current.appendingPathComponent("custom-buttons.js").path))
        }
    }

    @Test func lockedManifestCannotLeaveNewScriptsBesideTheOldVersion() throws {
        try fixture { publisher, source, current, legacy in
            let path = current.appendingPathComponent("manifest.json").path
            try fm.setAttributes([.immutable: true], ofItemAtPath: path)
            defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: path) }
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current, legacy: legacy) }
            try checkOriginal(current)
            try checkOriginal(legacy)
            #expect(publisher.publishedVersion.isEmpty)
            try fm.setAttributes([.immutable: false], ofItemAtPath: path)
            #expect(try publisher.publish(from: source, to: current, legacy: legacy) == .replaced)
        }
    }

    @Test func failureAfterSwitchingSecondFolderRollsBackBothCopies() throws {
        try fixture { publisher, source, current, legacy in
            #expect(throws: (any Error).self) {
                try publisher.publish(from: source, to: current, legacy: legacy) { phase, folder in
                    if phase == .switched && folder == legacy {
                        try self.fm.removeItem(at: folder.appendingPathComponent("video-button.js"))
                    }
                }
            }
            try checkOriginal(current)
            try checkOriginal(legacy)
            #expect(publisher.publishedVersion.isEmpty)
            #expect(try publisher.publish(from: source, to: current, legacy: legacy) == .replaced)
        }
    }

    @Test func rejectsPartialStagingAndUnexpectedFilesWithoutRemovingThem() throws {
        try fixture { publisher, source, current, _ in
            #expect(throws: (any Error).self) {
                try publisher.publish(from: source, to: current) { phase, folder in
                    if phase == .staged { try self.fm.removeItem(at: folder.appendingPathComponent("video-detection.js")) }
                }
            }
            try checkOriginal(current)
            let userFile = current.appendingPathComponent("personal.txt")
            #expect(throws: (any Error).self) {
                try publisher.publish(from: source, to: current) { phase, _ in
                    if phase == .staged { try Data("notes".utf8).write(to: userFile) }
                }
            }
            #expect(try Data(contentsOf: userFile) == Data("notes".utf8))
            try checkOriginal(current)
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current) }
        }
    }

    @Test func unrelatedIdentityAndInvalidManifestLeaveExistingFoldersUntouched() throws {
        try fixture { publisher, source, current, legacy in
            let manifest = current.appendingPathComponent("manifest.json")
            let old = try Data(contentsOf: manifest)
            var info = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
            info["key"] = "different"
            let foreign = try JSONSerialization.data(withJSONObject: info)
            try foreign.write(to: manifest)
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current, legacy: legacy) }
            #expect(try Data(contentsOf: manifest) == foreign)
            try checkOriginal(legacy)
            try old.write(to: manifest)
            try Data("{}".utf8).write(to: source.appendingPathComponent("manifest.json"))
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current, legacy: legacy) }
            try checkOriginal(current)
            try checkOriginal(legacy)
        }
    }

    @Test func firstInstallRollsBackOnFailureAndRejectsSymlinks() throws {
        try fixture { publisher, source, current, legacy in
            try fm.removeItem(at: current)
            #expect(throws: (any Error).self) {
                try publisher.publish(from: source, to: current) { phase, _ in
                    if phase == .switched { throw CocoaError(.fileWriteUnknown) }
                }
            }
            #expect(!fm.fileExists(atPath: current.path))
            try fm.createSymbolicLink(at: current, withDestinationURL: legacy)
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current) }
            try checkOriginal(legacy)
            try fm.removeItem(at: current)
            #expect(try publisher.publish(from: source, to: current) == .installed)
            let script = current.appendingPathComponent("popup.js")
            try fm.removeItem(at: script)
            try fm.createSymbolicLink(at: script, withDestinationURL: legacy.appendingPathComponent("popup.js"))
            #expect(throws: (any Error).self) { try publisher.publish(from: source, to: current) }
            #expect(try fm.destinationOfSymbolicLink(atPath: script.path) == legacy.appendingPathComponent("popup.js").path)
        }
    }
}
