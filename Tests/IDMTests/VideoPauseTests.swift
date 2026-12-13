import Foundation
import os
import Testing
@testable import IDM

struct VideoPauseTests {
    @Test func ordinaryVideoHasPauseAndResumeControls() {
        let id = UUID()
        var item = Item(id: id.uuidString, source: .video(id), title: "Test", rawTitle: "Test",
                        origin: "YouTube", category: .video, status: .running, downloaded: 172, total: 2630,
                        speed: 10, file: nil, createdAt: Date(), thumbRemote: nil, linkKey: "https://youtu.be/test")
        for stage in [VideoJob.Stage.preparing, .video, .audio] {
            item.videoStage = stage
            #expect(item.canPause)
            #expect(item.supportsPauseAll)
        }
        item.videoStage = nil
        item.status = .paused
        #expect(item.canPause)
        #expect(item.supportsPauseAll)
        item.status = .failed("Test")
        #expect(!item.canPause)
        item.status = .done
        #expect(!item.canPause)
        item.status = .running
        item.videoStage = .merging
        #expect(!item.canPause)
        #expect(!item.supportsPauseAll)
        item.videoStage = .video
        item.isLive = true
        #expect(!item.canPause)
        #expect(!item.supportsPauseAll)
        item.isLive = false
        item.linkKey = "https://weixin.qq.com/sph/example"
        #expect(!item.canPause)
        #expect(!item.supportsPauseAll)
    }

    @MainActor
    private func waitFor(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<150 {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @MainActor
    @Test(.enabled(if: MediaRuntime.ffmpegPath != nil))
    func quittingWhilePausedBeforeLaunchDoesNotStartTheDownloader() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let job = VideoJob(url: "https://example.org/early", title: "Early", site: "Test")
        let runner = VideoSiteRunner(downloader: { "/usr/bin/false" })
        defer { runner.cancelAll() }
        let error = OSAllocatedUnfairLock<String?>(initialState: nil)
        runner.start(job, into: root) { result in
            if result.state == .running && result.stage == .preparing {
                #expect(runner.setPaused(true, for: job.id) == .applied)
            } else if result.state == .failed {
                error.withLock { $0 = result.error }
            }
        }
        try #require(await waitFor { FileManager.default.fileExists(atPath: root.path) })
        try await Task.sleep(for: .milliseconds(150))
        #expect(error.withLock { $0 } == nil)
        runner.cancelAll()
        try #require(await waitFor { error.withLock { $0 } != nil })
        #expect(error.withLock { $0 } == L("下载已取消"))
        try #require(await waitFor { runner.setPaused(false, for: job.id) == .missing })
    }

    @MainActor
    @Test(.enabled(if: MediaRuntime.ffmpegPath != nil))
    func pausingOneProcessGroupStopsItsWriterButNotTheOtherDownload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("downloader")
        // 用子进程模拟实际传输。单独停下外层脚本时，子进程仍会写文件。
        let script = #"""
        #!/bin/sh
        while [ "$1" != "-P" ] && [ "$#" -gt 0 ]; do shift; done
        cd "$2" || exit 1
        echo "$$" >> starts
        (
            i=0
            while [ ! -f finish ] && [ "$i" -lt 300 ]; do
                printf x >> video.part
                i=$((i+1))
                echo "SDPROG $i 300 NA NA downloading"
                sleep 0.03
            done
        ) &
        wait
        mv video.part video.m4a
        echo "SDFILE $PWD/video.m4a"
        """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runner = VideoSiteRunner(downloader: { executable.path })
        defer { runner.cancelAll() }
        let first = VideoJob(url: "https://example.org/1", title: "1", site: "Test")
        let second = VideoJob(url: "https://example.org/2", title: "2", site: "Test")
        func file(_ job: VideoJob, _ name: String) -> URL { root.appendingPathComponent(job.title).appendingPathComponent(name) }
        func bytes(_ job: VideoJob) -> Int { (try? Data(contentsOf: file(job, "video.part")).count) ?? 0 }
        let finished = OSAllocatedUnfairLock(initialState: [UUID: VideoJob.State]())
        for job in [first, second] {
            runner.start(job, into: root.appendingPathComponent(job.title)) { result in
                if result.state != .running { finished.withLock { $0[job.id] = result.state } }
            }
        }
        try #require(await waitFor { bytes(first) >= 2 && bytes(second) >= 2 })
        try #require(runner.setPaused(true, for: first.id) == .applied)
        try await Task.sleep(for: .milliseconds(60))
        let held = bytes(first), other = bytes(second)
        try #require(await waitFor { bytes(second) >= other + 5 })
        #expect(bytes(first) == held)
        try #require(runner.setPaused(true, for: second.id) == .applied)
        runner.cancel(second.id)
        try #require(await waitFor { finished.withLock { $0[second.id] == .failed } })
        #expect(bytes(first) == held)
        try #require(runner.setPaused(false, for: first.id) == .applied)
        try #require(await waitFor { bytes(first) > held })
        try Data().write(to: file(first, "finish"))
        try #require(await waitFor { finished.withLock { $0[first.id] == .done } })
        #expect(try String(contentsOf: file(first, "starts"), encoding: .utf8).split(separator: "\n").count == 1)
        #expect(try Data(contentsOf: file(first, "video.m4a")).count > held)
    }
}
