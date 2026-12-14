import Foundation
import Testing
@testable import IDM

struct XCardTests {
    private let post = "https://x.com/example/status/123"
    private let master = "https://video.twimg.com/amplify_video/456/pl/main.m3u8?tag=14"

    @Test func onlyRetryMatchingNumberBeforeTransfer() {
        let job = VideoJob(url: post + "/video/1", title: "Example", site: "X")
        let state = JobState(job)
        for error in ["[twitter] 999: Video #1 is unavailable", "[twitter] 123: Video #2 is unavailable",
                      "Video #1 is unavailable", "HTTP Error 403"] {
            state.recordDiagnostic("ERROR: " + error)
            #expect(!state.shouldRetry(.xCard))
        }
        state.recordDiagnostic("ERROR: [twitter] 123: Video #1 is unavailable")
        #expect(state.shouldRetry(.xCard))
        _ = state.apply("SDPROG 1 20 NA NA downloading")
        #expect(!state.shouldRetry(.xCard))
        state.beginRetry()
        state.recordDiagnostic("ERROR: Login required")
        state.recordDiagnostic("ERROR: [twitter] 123: Video #1 is unavailable")
        #expect(!state.shouldRetry(.xCard))
    }

    @Test func cardMustMatchOriginalPostAndHaveOneVideo() throws {
        let target = try #require(XVideoTarget(post + "/video/1"))
        let second = try #require(XVideoTarget(post + "/video/2"))
        let valid: [String: Any] = ["_type":"video", "extractor_key":"Twitter", "display_id":"123", "formats":[["url":master]]]
        let data = try JSONSerialization.data(withJSONObject: valid)
        #expect(target.acceptsCard(data))
        #expect(!second.acceptsCard(data))
        for (field, value) in [("display_id","456" as Any), ("extractor_key","Generic"), ("entries", [valid]),
                               ("url","https://example.org/other"), ("requested_formats", [["url":"https://example.org/other"]]),
                               ("_type","playlist"), ("formats", [["url":"https://example.org/video.mp4"]]),
                               ("formats", [["url":master,"has_drm":true]])] {
            var bad = valid
            bad[field] = value
            #expect(try !target.acceptsCard(JSONSerialization.data(withJSONObject: bad)))
        }
    }

    @Test func rejectUnrelatedOrPartialStreams() {
        #expect(XVideoTarget.Playback(master) != nil)
        #expect(XVideoTarget.Playback("https://video.twimg.com/ext_tw_video/123/pu/pl/main.m3u8") != nil)
        #expect(XVideoTarget.Playback("https://video.twimg.com/ext_tw_video/123/vid/640x360/movie.mp4") != nil)
        for value in [master + "&range=0", master + "#other", post, "blob:https://x.com/token",
                      master.replacingOccurrences(of:"/pl/",with:"/pl/avc1/640x360/"),
                      master.replacingOccurrences(of:"twimg.com",with:"twimg.com.example.net"),
                      master.replacingOccurrences(of:"main.m3u8",with:"chunk.m4s")] {
            #expect(XVideoTarget.Playback(value) == nil)
        }
    }

    enum Route { case player, card, playlist }

    @Test(arguments: [Route.player, .card, .playlist])
    func retrySelectedVideo(_ route: Route) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = root.appendingPathComponent("mock")
        let script = #"""
        #!/bin/sh
        dir="$(dirname "$0")"
        echo attempt >> "$dir/calls"
        for arg in "$@"; do
          case "$arg" in
            https://x.com/example/status/123/video/1)
              echo "ERROR: [twitter] 123: Video #1 is unavailable" >&2
              exit 1;;
            https://x.com/example/status/123)
              echo "$@" > "$dir/probe"
              cat "$dir/card.json"
              exit 0;;
            --load-info-json)
              echo "$@" > "$dir/fallback"
              checked=yes;;
            https://video.twimg.com/*) echo "$@" > "$dir/fallback";;
            */idm-x-*.json)
              [ "$checked" = yes ] && cmp "$arg" "$dir/card.json" || exit 2
              ;;
          esac
        done
        echo sample > "$dir/sample.m4a"
        echo "SDFILE $dir/sample.m4a"
        """#
        try Data(script.utf8).write(to: exe)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        let runner = VideoSiteRunner(downloader: { exe.path }, prepareRuntime: { _ in nil }, ffmpegPath: { nil })
        let link = post + "/video/1"
        let job = VideoJob(url: link, title: "Example", site: "X", options: VideoOptions(audioOnly: true))
        let card = route == .playlist ? #"{"_type":"playlist","entries":[]}"#
            : #"{"_type":"video","extractor_key":"Twitter","display_id":"123","formats":[{"url":"https://video.twimg.com/amplify_video/456/pl/main.m3u8"}]}"#
        try Data(card.utf8).write(to: root.appendingPathComponent("card.json"))
        let playback = route == .player ? XVideoTarget.Playback(master) : nil
        let result: VideoJob = await withCheckedContinuation { done in
            runner.start(job, into: root, headers: ["Cookie":"test=fixture", "User-Agent":"private-agent"],
                         xPlayback: playback) { if $0.state != .running { done.resume(returning: $0) } }
        }
        #expect(result.id == job.id && result.url == link)
        let count = try String(contentsOf: root.appendingPathComponent("calls"), encoding: .utf8).split(separator: "\n").count
        #expect(count == (route == .card ? 3 : 2))
        if route != .player {
            let probe = try String(contentsOf: root.appendingPathComponent("probe"), encoding: .utf8)
            #expect(probe.contains("--simulate") && probe.contains("--ies ^twitter$") && probe.contains(post))
        }
        if route == .playlist {
            #expect(result.state == .failed && result.error == JobState.xPlaybackHint)
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("fallback").path))
            return
        }
        #expect(result.state == .done)
        let args = try String(contentsOf: root.appendingPathComponent("fallback"), encoding: .utf8)
        if route == .player {
            #expect(args.contains(master) && !args.contains("--cookies") && !args.contains("private-agent"))
            #expect(args.contains("--replace-in-metadata title ^.+$ X-123-1"))
        } else {
            #expect(args.contains("--load-info-json"))
        }
        #expect(try !String(decoding: JSONEncoder().encode(result), as: UTF8.self).contains("video.twimg.com"))
    }
}
