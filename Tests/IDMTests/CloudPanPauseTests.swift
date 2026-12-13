import Foundation
import Testing
@testable import IDM

@MainActor
struct CloudPanPauseTests {
    @Test func allThreeProvidersOfferBothControls() {
        let sources: [(String, Item.Source)] = [
            ("百度网盘", .baidu(UUID())), ("夸克网盘", .engine("quark")), ("阿里云盘", .engine("alipan"))
        ]
        for (origin, source) in sources {
            var item = Item(id: origin, source: source, title: "Test", rawTitle: "Test", origin: origin,
                            category: .cloud, status: .running, downloaded: 12, total: 100, speed: 3,
                            file: nil, createdAt: Date(), thumbRemote: nil, linkKey: "test")
            for status in [Item.Status.running, .paused] {
                item.status = status
                #expect(item.canPause)
                #expect(item.supportsPauseAll)
            }
            item.status = .failed("error")
            #expect(!item.supportsPauseAll)
            item.status = .done
            #expect(!item.supportsPauseAll)
        }
    }

    @Test func quarkAndAlipanKeepTheirControlsOnSharedDownloadHosts() {
        for provider in CloudPanProvider.allCases {
            let meta = EngineTask.Meta(req: .init(url: "https://cdn.example.org/movie.mp4"),
                                       res: .init(name: "movie.mp4", size: 100), opts: .init(path: "/tmp"))
            var task = EngineTask(id: provider.rawValue, status: "running", meta: meta,
                                  progress: .init(speed: 42, downloaded: 25))
            for (raw, status) in [("running", Item.Status.running), ("pause", .paused), ("running", .running)] {
                task.status = raw
                let item = DownloadStore.item(from: task, provider: provider)
                #expect(item.source == .engine(task.id))
                #expect(item.origin == provider.displayName)
                #expect(item.category == .cloud)
                #expect(item.status == status)
                #expect(item.canPause && item.supportsPauseAll)
                #expect(item.downloaded == 25)
                #expect(item.speed == (status == .paused ? 0 : 42))
            }
        }
    }

    private func waitFor(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(25))
        }
        return condition()
    }

    private func fixture() throws -> (root: URL, executable: URL, storage: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let executable = root.appendingPathComponent("bdpan")
        let script = #"""
        #!/bin/sh
        root="$(dirname "$0")"
        case "$1" in
          transfer) printf '{"items":[{"name":"sample.txt","size":100,"is_dir":false}]}' ; exit 0;;
          ls) printf '[{"path":"/apps/bdpan/%s/sample.txt","size":100,"isdir":false,"md5":"aed563ecafb4bcc5654c597a421547b2"}]' "$2"; exit 0;;
          download) ;;
          *) exit 1;;
        esac
        echo "$$" >> "$root/starts"
        file="$3"
        if [ -d "$file" ]; then file="$file/sample.txt"; fi
        (
          for i in $(seq 1 100); do
            printf x >> "$file.part" || exit 1
            if [ ! -f "$root/finish" ]; then sleep 0.04; fi
          done
        ) &
        wait
        mv "$file.part" "$file" || exit 1
        printf '{"code":0}'
        """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return (root, executable, root.appendingPathComponent("tasks.json"))
    }

    @Test func baiduCanPauseBeforeLaunchAndResumeTheSameWriter() async throws {
        let (root, executable, storage) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let downloads = BaiduDownloads(storage: storage)
        defer { downloads.shutdown() }
        let share = try #require(URL(string: "https://pan.baidu.com/s/demo?pwd=test"))
        downloads.start(share: share, directory: root, executable: executable, knownTotalBytes: 100)
        let id = try #require(downloads.items.first.flatMap { UUID(uuidString: $0.id) })
        let starts = root.appendingPathComponent("starts")
        downloads.setPaused(true, for: id)
        try await Task.sleep(for: .milliseconds(150))
        #expect(downloads.items.first?.status == .paused)
        #expect(downloads.items.first?.location == nil)
        #expect(!FileManager.default.fileExists(atPath: starts.path))
        downloads.setPaused(false, for: id)
        let file = root.appendingPathComponent(".shandian-baidu-\(id)/sample.txt.part")
        func bytes() -> Int { (try? Data(contentsOf: file).count) ?? 0 }
        try #require(await waitFor { bytes() >= 3 })
        downloads.refreshProgress()
        #expect((downloads.items.first?.speed ?? 0) > 0)
        downloads.setPaused(true, for: id)
        downloads.setPaused(true, for: id)
        let held = bytes()
        try await Task.sleep(for: .milliseconds(300))
        downloads.refreshProgress()
        let paused = try #require(downloads.items.first)
        #expect(paused.status == .paused)
        #expect(paused.downloaded == held && bytes() == held)
        #expect(paused.avgSpeed == 0 && paused.speed == 0)
        #expect(BaiduDownloads(storage: storage).items.first?.status == .paused)
        #expect(try !String(contentsOf: storage, encoding: .utf8).contains("pwd=test"))
        downloads.setPaused(false, for: id)
        #expect(downloads.items.first?.status == .running)
        try #require(await waitFor { bytes() > held })
        try Data().write(to: root.appendingPathComponent("finish"))
        try #require(await waitFor { downloads.items.first?.status == .done })
        #expect(try String(contentsOf: starts, encoding: .utf8).split(separator: "\n").count == 1)
        #expect(try Data(contentsOf: root.appendingPathComponent("sample.txt")) == Data(repeating: 120, count: 100))
    }

    @Test func removingOrQuittingWhilePausedReleasesBaiduProcesses() async throws {
        let (root, executable, storage) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let downloads = BaiduDownloads(storage: storage)
        defer { downloads.shutdown() }
        let starts = root.appendingPathComponent("starts")
        for remove in [true, false] {
            let share = try #require(URL(string: "https://pan.baidu.com/s/\(UUID())"))
            downloads.start(share: share, directory: root, executable: executable, knownTotalBytes: 100)
            let id = try #require(downloads.items.first.flatMap { UUID(uuidString: $0.id) })
            let part = root.appendingPathComponent(".shandian-baidu-\(id)/sample.txt.part")
            try #require(await waitFor { FileManager.default.fileExists(atPath: part.path) })
            downloads.setPaused(true, for: id)
            let pid = try #require(try String(contentsOf: starts, encoding: .utf8).split(separator: "\n").last.flatMap { Int32($0) })
            if remove {
                downloads.remove(id)
                try #require(await waitFor { !FileManager.default.fileExists(atPath: part.path) })
                #expect(downloads.items.isEmpty)
            } else {
                downloads.shutdown()
                #expect(BaiduDownloads(storage: storage).items.first?.status == .paused)
                #expect(FileManager.default.fileExists(atPath: part.path))
            }
            try #require(await waitFor { kill(pid, 0) != 0 && errno == ESRCH })
            #expect(FileManager.default.fileExists(atPath: root.path))
        }
    }

    @Test func interruptedBaiduDownloadWaitsForExplicitResumeAndKeepsOriginalPartial() async throws {
        let (root, executable, storage) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let stage = root.appendingPathComponent(".shandian-baidu-\(id)")
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        let partial = stage.appendingPathComponent("sample.txt.part")
        let prefix = Data(repeating: 120, count: 80)
        try prefix.write(to: partial)
        let record: [String: Any] = ["id": id.uuidString, "key": "mock", "directory": root.absoluteString,
            "createdAt": 0, "bytes": 0, "transferID": UUID().uuidString, "expectedFiles": ["sample.txt": 100],
            "selectedFSIDs": ["123"]]
        try JSONSerialization.data(withJSONObject: [record]).write(to: storage)
        let downloads = BaiduDownloads(storage: storage)
        defer { downloads.shutdown() }
        let item = try #require(downloads.items.first)
        #expect(item.status == .paused && item.canPause && item.supportsPauseAll)
        #expect(item.downloaded == 80 && item.speed == 0)
        #expect(try Data(contentsOf: partial) == prefix)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("starts").path))
        downloads.setPaused(false, for: id, executable: executable)
        try #require(await waitFor {
            downloads.refreshProgress()
            let bytes = downloads.items.first?.downloaded ?? 0
            return bytes > 0 && bytes < 80
        })
        downloads.setPaused(true, for: id)
        #expect(try Data(contentsOf: partial) == prefix)
        #expect(downloads.items.first?.status == .paused)
        downloads.setPaused(false, for: id)
        try Data().write(to: root.appendingPathComponent("finish"))
        try #require(await waitFor { downloads.items.first?.status == .done })
        #expect(downloads.items.first?.downloaded == 100)
    }
}
