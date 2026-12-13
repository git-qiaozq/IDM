import Foundation
import Testing
@testable import IDM

struct MCPSubtitleSampleTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SHANDIAN_MCP_TEST_SAMPLE"] != nil))
    func testLocalJobReturnsNewBilingualArtifact() async throws {
        let directory = try #require(ProcessInfo.processInfo.environment["SHANDIAN_MCP_TEST_SAMPLE"])
        let store = DownloadStore(startServices: false)
        var config = SubtitlePolishConfig()
        config.aiEnabled = true; config.provider = .ollama; config.model = "qwen3:8b"
        if let raw = ProcessInfo.processInfo.environment["IDM_SUBTITLE_FIXTURE_PORT"], let port = UInt16(raw), port > 0 {
            config.provider = .custom
            config.baseURL = "http://127.0.0.1:\(port)/v1"
            config.model = "subtitle-fixture"
        }
        config.verifiesPublicSubtitleTerms = false
        config.allowsDeepSeekSubtitleReview = false
        config.bilingual = false // MCP requests bilingual for this task, without saving configuration.
        let video = URL(fileURLWithPath: directory).appendingPathComponent("MCP Test Clip.mp4")
        let req = MCPSubtitleRequest(action: "translate", id: UUID(), file: video.path)
        let started = await store.handleMCPSubtitles(req, config: config)
        #expect(started.status == "running", Comment(rawValue: started.message ?? ""))
        #expect(started.id == req.id)
        let dup = await store.handleMCPSubtitles(req, config: config)
        #expect(dup.id == req.id)
        let conflict = await store.handleMCPSubtitles(.init(action: "translate", id: req.id, file: video.path + ".other"), config: config)
        #expect(conflict.status == "conflict")
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(500))
            let reply = await store.handleMCPSubtitles(.init(action: "status", id: started.id), config: config)
            guard reply.status == "finished" else { continue }
            #expect(reply.subtitleStatus == "done", Comment(rawValue: reply.message ?? ""))
            let path = try #require(reply.subtitlePath)
            #expect(store.notice?.contains(URL(fileURLWithPath: path).lastPathComponent) == true)
            #expect(store.noticeAction?.forText == store.notice)
            let s = try String(contentsOfFile: path, encoding: .utf8)
            #expect(s.contains("Secondary"))
            #expect(s.contains("This is a Git repository."))
            #expect(s.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) })
            print("MCP LOCAL REAL OUTPUT", reply.videoStatus ?? "", reply.subtitleStatus ?? "", path)
            return
        }
        Issue.record("MCP translation did not finish")
    }
}

// Uses the same runner as the desktop download, not a shell approximation.
extension MCPSubtitleSampleTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SHANDIAN_MCP_TEST_LIVE_DIR"] != nil))
    func testLiveYouTubeUsingIDMRunner() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["SHANDIAN_MCP_TEST_LIVE_DIR"])
        let url = "https://www.youtube.com/watch?v=y-an0v208A0"
        let runner = VideoSiteRunner(downloader: { "/Applications/IDM.app/Contents/Resources/yt-dlp_macos/yt-dlp_macos" })
        let job = VideoJob(url: url, title: url, site: "YouTube", options: .init(maxHeight: 480))
        let (updates, continuation) = AsyncStream<VideoJob>.makeStream(bufferingPolicy: .bufferingNewest(5))
        let timer = Task {
            try? await Task.sleep(for: .seconds(50))
            if !Task.isCancelled { runner.cancel(job.id); continuation.finish() }
        }
        defer { timer.cancel(); runner.cancel(job.id) }
        var config = SubtitlePolishConfig()
        config.aiEnabled = false
        runner.start(job, into: URL(fileURLWithPath: path), subtitleConfig: config) { continuation.yield($0) }
        for await next in updates where next.state != .running {
            if next.state == .failed {
                print("MCP LIVE YOUTUBE FAILED:", next.error ?? "未返回原因")
                Issue.record("The actual IDM download did not obtain media.")
                return
            }
            let path = try #require(next.filePath)
            #expect(FileManager.default.isReadableFile(atPath: path))
            #expect(next.downloaded > 0)
            print("MCP LIVE YOUTUBE VERIFIED:", next.downloaded, "bytes", path)
            return
        }
        Issue.record("The actual IDM download did not finish within 50 seconds.")
    }
}
