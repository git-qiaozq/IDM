import Foundation
import Testing
@testable import IDM

struct RC1SubtitleEvidenceTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SHANDIAN_RC1_SUBTITLE_ROOT"] != nil))
    func testLocalRealExcerpt() async throws {
        let env = ProcessInfo.processInfo.environment
        let root = try #require(env["SHANDIAN_RC1_SUBTITLE_ROOT"])
        let qa = URL(fileURLWithPath: root).standardizedFileURL.resolvingSymlinksInPath()
        #expect(EngineConfig.supportDir.resolvingSymlinksInPath().path.hasPrefix(qa.path + "/isolated-home/"))
        guard EngineConfig.supportDir.resolvingSymlinksInPath().path.hasPrefix(qa.path + "/isolated-home/") else { return }
        let video = qa.appendingPathComponent("verified-nasa/NASA excerpt.mp4")
        var config = SubtitlePolishConfig()
        config.aiEnabled = true
        config.provider = .ollama
        config.model = "qwen3:8b"
        config.verifiesPublicSubtitleTerms = false
        config.allowsDeepSeekSubtitleReview = false
        #expect(config.usesLocalEndpoint)
        #expect(config.effectiveAPIKey.isEmpty)
        let store = DownloadStore(startServices: false)
        let id = UUID()
        let clock = ContinuousClock.now
        let receipt = await store.handleMCPSubtitles(.init(action: "translate", id: id, file: video.path), config: config)
        #expect(receipt.status == "running", Comment(rawValue: receipt.message ?? ""))
        guard receipt.status == "running" else { return }
        for _ in 0..<100 {
            try await Task.sleep(for: .seconds(2))
            let reply = await store.handleMCPSubtitles(.init(action: "status", id: id), config: config)
            if reply.status != "finished" { continue }
            print("RC1_LOCAL_EXCERPT terminal", reply.subtitleStatus ?? "none", "elapsed", clock.duration(to: .now))
            #expect(reply.subtitleStatus == "done", Comment(rawValue: reply.message ?? ""))
            let path = try #require(reply.subtitlePath)
            #expect(path.hasPrefix(video.deletingLastPathComponent().path + "/"))
            let result = try String(contentsOfFile: path, encoding: .utf8)
            #expect(result.contains("Will climate change drastically reduce our food production"))
            #expect(result.contains("Secondary"))
            #expect(result.unicodeScalars.filter { (0x4e00...0x9fff).contains($0.value) }.count > 35)
            return
        }
        Issue.record("No terminal result")
    }
}
