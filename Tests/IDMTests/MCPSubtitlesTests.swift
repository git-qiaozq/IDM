import Foundation
import XCTest
@testable import IDM

final class MCPSubtitlesTests: XCTestCase {
    @MainActor
    func testAuthAndOriginGuards() async throws {
        let gateway = Gateway(store: nil, token: "fixture", handoffReady: { true }) { _,_,_,_,_ in }
        for (extra, expected) in [
            ("", 403),
            ("X-Api-Token: fixture\r\nOrigin: https://example.org\r\n", 403),
            ("X-Api-Token: fixture\r\nSec-Fetch-Site: cross-site\r\n", 403),
            ("X-Api-Token: fixture\r\n", 400)
        ] {
            let body = #"{"action":"check"}"#
            let raw = "POST /mcp/subtitles HTTP/1.1\r\nHost: 127.0.0.1:6800\r\n" + extra
                + "Content-Length: \(body.utf8.count)\r\n\r\n" + body
            let request = try XCTUnwrap(Gateway.Request(Data(raw.utf8)))
            let response = await gateway.handle(request)
            XCTAssertEqual(response.0, expected)
        }
    }

    @MainActor
    func testSetupAndInputBoundaries() async throws {
        var config = SubtitlePolishConfig()
        config.aiEnabled = false
        let store = DownloadStore(startServices: false)
        let id = UUID()
        let reply = await store.handleMCPSubtitles(.init(action: "translate", id: id, url: "https://www.youtube.com/watch?v=y-an0v208A0"), config: config)
        XCTAssertEqual(reply.status, "needs_setup")
        XCTAssertNil(reply.id)
        XCTAssertTrue(reply.settings?.contains("视频字幕") == true)
        let status = await store.handleMCPSubtitles(.init(action: "status", id: id), config: config)
        XCTAssertEqual(status.status, "not_found")
        config.aiEnabled = true
        config.provider = .ollama
        config.model = "qwen3"
        XCTAssertEqual(MCPSubtitlePolicy.configState(config).status, "local_unreachable")
        XCTAssertEqual(MCPSubtitlePolicy.configState(config, localModels: []).status, "local_model_missing")
        XCTAssertEqual(MCPSubtitlePolicy.configState(config, localModels: ["qwen3:latest"]).status, "configured")
        XCTAssertNotNil(MCPSubtitlePolicy.videoLink("https://www.youtube.com/watch?v=y-an0v208A0"))
        XCTAssertNil(MCPSubtitlePolicy.videoLink("https://example.org/file.zip"))
        XCTAssertNil(MCPSubtitlePolicy.videoLink("https://username:password@www.youtube.com/watch?v=y-an0v208A0"))
        XCTAssertNil(MCPSubtitlePolicy.localVideo("relative.mp4"))
    }
}
