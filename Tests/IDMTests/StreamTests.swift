import Foundation
import XCTest
@testable import IDM

final class StreamTests: XCTestCase {
    // 独立测试进程没有应用资源目录。用打包脚本固定的真实压缩包验证安装及重新加载，
    // 不依赖用户目录里未经核验的旧版本，也不改变正在运行的应用所用的组件。
    private func streamRunner() throws -> VideoSiteRunner {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let build = try String(contentsOf: root.appendingPathComponent("script/build_app.sh"), encoding: .utf8)
        func setting(_ key: String) throws -> String {
            let prefix = key + "=\""
            let line = try XCTUnwrap(build.split(separator: "\n").first { $0.hasPrefix(prefix) && $0.hasSuffix("\"") })
            return String(line.dropFirst(prefix.count).dropLast())
        }
        let tag = try setting("YTDLP_VERSION")
        let sha = try setting("YTDLP_SHA256")
        let archive = root.appendingPathComponent("tmp/yt-dlp-" + tag + "/" + VerifiedYtDlp.filename)
        let size = try XCTUnwrap(MediaToolIntegrity.Stamp(archive)?.size, "请先构建应用以准备视频下载组件")
        let artifact = VerifiedYtDlp.Artifact(tag: tag, sha: sha, size: size)
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: workspace) }
        let sums = Data((sha + "  " + VerifiedYtDlp.filename).utf8)
        _ = try XCTUnwrap(VerifiedYtDlp.stage(artifact, sums: sums, zip: archive, in: workspace, minimum: "2020.01.01"))
        let pointer = try XCTUnwrap(VerifiedYtDlp.restored(in: workspace, minimum: tag))
        let tool = pointer.tool(in: workspace).path
        return VideoSiteRunner(downloader: { tool })
    }

    func testStreamClassificationAndSafeReferer() {
        XCTAssertEqual(LinkKind.of("https://example.com/a.M3U8?signature=redacted"), .videoSite)
        XCTAssertEqual(LinkKind.of("https://example.com/a.mpd?x=1"), .videoSite)
        XCTAssertEqual(LinkKind.of("https://example.com/a.mp4"), .http)
        XCTAssertEqual(VideoSiteRunner.safeRequestArguments(["Referer": "https://example.com/page?private=1#x", "Cookie": "secret"]), ["--referer", "https://example.com/page"])
        XCTAssertEqual(VideoSiteRunner.safeRequestArguments(["Referer": "https://example.com/\r\nInjected: x"]), [])
    }

    func testTemporaryCookieFileIsHostScopedAndPrivate() throws {
        let file = try XCTUnwrap(VideoSiteRunner.temporaryCookieFile(["Cookie": "fixture=allowed; second=value"], for: "https://media.example.com/watch"))
        defer { try? FileManager.default.removeItem(at: file) }
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("media.example.com\tFALSE\t/\tTRUE\t0\tfixture\tallowed"))
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertNil(VideoSiteRunner.temporaryCookieFile(["Cookie": "bad\nname=value"], for: "https://media.example.com/"))
    }

    func testAuthenticatedExtensionlessStreamWhenFixtureIsAvailable() throws {
        guard let base = ProcessInfo.processInfo.environment["IDM_TEST_STREAM_BASE"] else { throw XCTSkip("仅在显式提供本地流测试服务时执行") }
        let finished = expectation(description: "带 Cookie 的无后缀 HLS")
        let runner = try streamRunner()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("idm-stream-auth-" + UUID().uuidString)
        let job = VideoJob(url: base + "/protected/stream", title: "fixture", site: "测试")
        let temp = FileManager.default.temporaryDirectory
        let before = Set((try? FileManager.default.contentsOfDirectory(atPath: temp.path)) ?? [])
        runner.start(job, into: directory, headers: ["Referer": base + "/page", "Cookie": "fixture=allowed"]) { result in
            guard result.state != .running else { return }
            XCTAssertEqual(result.state, .done, result.error ?? "")
            XCTAssertNotNil(result.filePath)
            if let path = result.filePath { XCTAssertTrue(FileManager.default.fileExists(atPath: path)) }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 45)
        let after = Set((try? FileManager.default.contentsOfDirectory(atPath: temp.path)) ?? [])
        XCTAssertTrue(after.subtracting(before).filter { $0.hasPrefix("idm-cookies-") }.isEmpty)
    }

    func testProtectedStreamWithoutCookieFailsWhenFixtureIsAvailable() throws {
        guard let base = ProcessInfo.processInfo.environment["IDM_TEST_STREAM_BASE"] else { throw XCTSkip("仅在显式提供本地流测试服务时执行") }
        let finished = expectation(description: "无登录信息不得误报成功")
        let runner = try streamRunner()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("idm-stream-denied-" + UUID().uuidString)
        let job = VideoJob(url: base + "/protected/stream", title: "fixture", site: "测试")
        runner.start(job, into: directory) { result in
            guard result.state != .running else { return }
            XCTAssertEqual(result.state, .failed)
            XCTAssertNil(result.filePath)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 45)
    }

    func testRealStreamDownloadWhenFixtureIsAvailable() throws {
        guard let base = ProcessInfo.processInfo.environment["IDM_TEST_STREAM_BASE"] else { throw XCTSkip("仅在显式提供本地流测试服务时执行") }
        for name in ["encrypted.m3u8", "stream.mpd"] {
            let finished = expectation(description: name)
            let runner = try streamRunner()
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("idm-stream-" + UUID().uuidString)
            let job = VideoJob(url: base + "/" + name, title: name, site: "测试")
            runner.start(job, into: directory, headers: ["Referer": base + "/page"]) { result in
                guard result.state != .running else { return }
                XCTAssertEqual(result.state, .done, result.error ?? "")
                XCTAssertNotNil(result.filePath)
                if let path = result.filePath { XCTAssertTrue(FileManager.default.fileExists(atPath: path)) }
                finished.fulfill()
            }
            wait(for: [finished], timeout: 45)
        }
    }
}
