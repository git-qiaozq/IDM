import Foundation
import Testing
@testable import IDM

struct CustomVideoButtonTests {
    @Test func onlyFullExtensionCanMatchLocalFingerprints() {
        let path = "/extension/custom-video-buttons"
        #expect(CustomVideoSites.fingerprints(["example.org"]) == ["v6vDdDKViwYzYNOtZGHJxHNa5/jt1GWSpeDwFFKy5LU="])
        #expect(Gateway.allowsExtensionRequest(origin: Gateway.extensionOrigin, method: "POST", path: path))
        for origin in [Gateway.chromeStoreOrigin, Gateway.edgeStoreOrigin, "https://example.org"] {
            #expect(!Gateway.allowsExtensionRequest(origin: origin, method: "POST", path: path))
        }
    }

    @Test func refreshOnlyBeforeMediaAndWhenSiteRequestsReload() {
        let job = VideoJob(url: "https://video.example.org/watch/123", title: "Test", site: "Example")
        let state = JobState(job)
        for message in ["HTTP Error 403", "HTTP Error 429", "Authorization failed", "Private video. Login required", "DRM"] {
            state.recordDiagnostic("ERROR: " + message)
            #expect(!state.shouldRetry(.refreshPage))
        }
        let error = "[Example] 123: Authorization failed. Try to reload page."
        state.recordDiagnostic("ERROR: " + error)
        #expect(state.shouldRetry(.refreshPage))
        #expect(!state.shouldRetry(.none))
        #expect(!state.shouldRetry(.youtube))
        #expect(!JobState.readableError(error).contains("[Example]"))
        state.beginRetry()
        #expect(!state.shouldRetry(.refreshPage))
        state.recordDiagnostic("ERROR: " + error)
        #expect(state.apply("SDPROG 2048 4096 NA NA downloading")?.downloaded == 2048)
        #expect(!state.shouldRetry(.refreshPage))
        let finished = JobState(job)
        finished.recordDiagnostic("ERROR: " + error)
        _ = finished.apply("SDFILE /tmp/finished.mp4")
        #expect(!finished.shouldRetry(.refreshPage))
    }

    @Test(.enabled(if: MediaRuntime.ffmpegPath != nil))
    func freshRetryUsesThePageWithoutStaleBrowserContextExactlyOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let executable = folder.appendingPathComponent("mock-downloader")
        let script = #"""
        #!/bin/sh
        dir="$(dirname "$0")"
        echo attempt >> "$dir/events"
        for opt in "$@"; do
          case "$opt" in
            --cookies|--user-agent|--referer|--ignore-config|--no-cache-dir|https://video.example.org/watch/123) echo "$opt" >> "$dir/events";;
          esac
        done
        if [ ! -f "$dir/once" ] || [ -f "$dir/always-fail" ]; then
          touch "$dir/once"
          echo 'ERROR: [Example] Authorization failed. Try to reload page.' >&2
          exit 1
        fi
        printf 'sample' > "$dir/test.m4a"
        echo "SDFILE $dir/test.m4a"
        """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let url = "https://video.example.org/watch/123"
        let runner = VideoSiteRunner(downloader: { executable.path }, customPageMatch: { $0 == url })
        func run() async -> VideoJob {
            var job = VideoJob(url: url, title: "Test", site: "Example")
            job.options = VideoOptions(audioOnly: true)
            return await withCheckedContinuation { done in
                runner.start(job, into: folder, headers: ["Cookie": "test=demo", "User-Agent": "Test", "Referer": url]) {
                    if $0.state != .running { done.resume(returning: $0) }
                }
            }
        }
        let events = folder.appendingPathComponent("events")
        let completed = await run()
        #expect(completed.state == .done)
        let attempts = try String(contentsOf: events, encoding: .utf8).components(separatedBy: "attempt\n").dropFirst()
        try #require(attempts.count == 2)
        let first = try #require(attempts.first)
        let second = try #require(attempts.last)
        for flag in ["--cookies", "--user-agent", "--referer"] {
            #expect(first.contains(flag))
            #expect(!second.contains(flag))
        }
        #expect(second.contains("--ignore-config") && second.contains("--no-cache-dir"))
        #expect(first.contains(url) && second.contains(url))
        try Data().write(to: events)
        try Data().write(to: folder.appendingPathComponent("always-fail"))
        let failed = await run()
        #expect(failed.state == .failed)
        #expect(try String(contentsOf: events, encoding: .utf8).components(separatedBy: "attempt\n").count == 3)
    }
}

extension CustomVideoButtonTests {
    @Test func connectionRetryExcludesPermissionsLiveAndCompletedOutput() {
        let state = JobState(VideoJob(url: "https://video.example.org/watch/123", title: "Test", site: "Example"))
        for error in ["Login required. Connection reset", "HTTP Error 429: Broken pipe",
                      "ProxyError: 407 Proxy Authentication Required", "SSL handshake: certificate verify failed",
                      "HTTP Error 403: Connection reset"] {
            state.beginRetry()
            state.recordDiagnostic("ERROR: " + error)
            #expect(!state.shouldRetryTransfer(.network))
        }
        state.beginRetry()
        state.recordDiagnostic("ERROR: ProxyError: Cannot connect to proxy")
        #expect(state.shouldRetryConnection && state.shouldRetryTransfer(.xCard))
        #expect(!state.shouldRetryTransfer(.none))
        _ = state.apply("SDFILE /tmp/example.mp4")
        #expect(!state.shouldRetryTransfer(.network))
        state.beginRetry()
        _ = state.apply("SDISLIVE True")
        state.recordDiagnostic("ERROR: Connection reset")
        #expect(!state.shouldRetryTransfer(.network))
    }

    @Test(arguments: [true, false])
    func transientFailureKeepsRouteAndSession(_ custom: Bool) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let exe = dir.appendingPathComponent("test-runner")
        let script = #"""
        #!/bin/sh
        printf '%s\n' "$*" >> "$0.args"
        echo 'ERROR: ProxyError: tunnel connection failed' >&2
        exit 1
        """#
        try Data(script.utf8).write(to: exe)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        let runner = VideoSiteRunner(downloader: { exe.path }, customPageMatch: {_ in custom},
                                     prepareRuntime: {_ in nil}, ffmpegPath: {nil})
        let url = "https://video.example.org/watch/123"
        let job = VideoJob(url: url, title: "Test", site: "Example", options: VideoOptions(audioOnly: true))
        let result: VideoJob = await withCheckedContinuation { done in
            runner.start(job, into: dir, headers: ["User-Agent":"fixture-agent","Referer":url]) {
                if $0.state != .running { done.resume(returning: $0) }
            }
        }
        #expect(result.state == .failed)
        let calls = try String(contentsOfFile: exe.path + ".args", encoding: .utf8).split(separator: "\n").map(String.init)
        try #require(calls.count == 2)
        #expect(calls[0].contains("fixture-agent") && !calls[0].contains("--force-ipv4"))
        #expect(calls[1].contains("--force-ipv4"))
        #expect(calls[1].replacingOccurrences(of: "--force-ipv4 ", with: "") == calls[0])
    }
}
