import Foundation
import Testing
@testable import IDM

struct RecordProtectionTests {
    @Test func existingRecordsSurviveMalformedJSONAndConcurrentChange() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["removed", "pending", "cloud", "videos"] {
            let file = folder.appendingPathComponent(name + ".json")
            var records = VideoRecordFile(url: file, iso8601: name == "removed" || name == "cloud")
            #expect(try records.load(Date.self).isEmpty)
            let date = Date(timeIntervalSince1970: 1_600_000_000)
            let saved = try records.save([date])
            #expect(saved)
            #expect(try records.load(Date.self) == [date])
            let corrupt = Data("[damaged".utf8)
            try corrupt.write(to: file)
            let changed = try records.save([date])
            #expect(!changed)
            #expect(throws: (any Error).self) { try records.load(Date.self) }
            let overwritten = try records.save([date])
            #expect(!overwritten)
            #expect(try Data(contentsOf: file) == corrupt)
        }
    }

    @MainActor @Test func oldAmbiguousTrashRecordNeverRevealsExistingFolder() throws {
        let path = FileManager.default.temporaryDirectory.path
        var raw = DownloadStore.RemovedRecord(id: "x", title: "old", origin: "old", link: "",
                                            path: path, size: 0, removedAt: .now, filesTrashed: true)
        let data = try JSONEncoder().encode(raw)
        raw = try JSONDecoder().decode(DownloadStore.RemovedRecord.self, from: data)
        #expect(raw.moveResult == nil)
        #expect(raw.revealURL == nil)
        #expect(!raw.hasDownloadLink)
        #expect(raw.stateLabel == L("旧记录，文件位置未核实"))
    }

    @MainActor @Test func trashRecordRevealsOnlySameFileAndConfirmedMovesNeverReveal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("sample.txt")
        try Data("original".utf8).write(to: file)
        let identity = try #require(DownloadStore.FileIdentity.at(file))
        var record = DownloadStore.RemovedRecord(id: "x", title: "title", origin: "origin", link: "https://example.com/sample",
            path: file.path, size: 8, removedAt: .now, filesTrashed: false, identity: identity, moveResult: .notRequested)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        record = try dec.decode(DownloadStore.RemovedRecord.self, from: enc.encode(record))
        #expect(record.revealURL == file)
        #expect(record.hasDownloadLink)
        record.moveResult = .pending
        #expect(record.revealURL == nil)
        record.moveResult = .failed
        #expect(record.revealURL == file)
        try FileManager.default.moveItem(at: file, to: root.appendingPathComponent("kept-original.txt"))
        try Data("unrelated".utf8).write(to: file)
        #expect(record.revealURL == nil)
        record.moveResult = .confirmed
        record.filesTrashed = true
        #expect(record.revealURL == nil)
        #expect(record.stateLabel == L("文件已移到废纸篓"))
    }

    @MainActor @Test func neverRecycleSharedDestinations() {
        let root = Folders.downloads
        let file = root.appendingPathComponent("example.mp4")
        var item = Item(id: "test", source: .engine("test"), title: "example", rawTitle: "example",
                        origin: "example.org", category: .movie, status: .done, downloaded: 1, total: 1,
                        speed: 0, file: file, createdAt: Date(), thumbRemote: nil, linkKey: "example", location: root)
        #expect(DownloadStore.removalTarget(for: item) == file)
        item.file = root
        #expect(DownloadStore.removalTarget(for: item) == nil)
        item.file = file
        item.fileGone = true
        #expect(DownloadStore.removalTarget(for: item) == nil)
        item.fileGone = false
        item.source = .cloud("test")
        #expect(DownloadStore.removalTarget(for: item) == nil)
    }
}
