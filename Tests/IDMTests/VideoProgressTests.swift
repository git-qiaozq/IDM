import Foundation
import Testing
@testable import IDM

struct VideoProgressTests {
    private func makeState(_ site: String) -> JobState {
        JobState(VideoJob(url: site == "X" ? "https://x.com/example/status/123/video/2" : "https://example.org/watch/123", title: "test", site: site))
    }

    @MainActor @Test(arguments: ["X", "example.org", "YouTube"])
    func fragmentsShowEstimatedSizeAndDeterminateProgress(_ site: String) throws {
        let state = makeState(site)
        _ = state.apply("SDFMT hls")
        _ = state.apply("SDSIZE NA NA NA NA NA NA NA NA")
        let job = try #require(state.apply("SDPROG 25000 NA 5 20 downloading 105000"))
        let item = DownloadStore.item(from: job)
        #expect(job.total == 0 && item.estimatedTotal == 105000)
        #expect(item.rowProgressFraction == 0.25 && item.videoDownloadPercent == "25%")
        #expect(!item.rowShowsActivity)
        let next = try #require(state.apply("SDFMT mp4"))
        #expect(next.estimatedTotal == nil && next.progress == nil)
        let exact = try #require(state.apply("SDPROG 20000 80000 NA NA downloading 91000"))
        #expect(exact.total == 80000 && exact.estimatedTotal == nil)
        #expect(DownloadStore.item(from: exact).videoDownloadPercent == "25%")
    }

    @MainActor @Test(arguments: ["X", "example.org", "YouTube"])
    func fallbackUsesMetadataOrCompletedFragmentsAndKeepsUnknownSizesUnknown(_ site: String) throws {
        for (sizes, progress, estimate) in [
            ("88000 NA NA NA NA", "22000 NA NA NA downloading NA", 88000),
            ("NA NA NA 10 80", "25000 NA NA NA downloading NA", 100000),
            ("NA NA NA NA NA", "25000 NA 5 20 downloading NA", 100000),
            ("NA NA NA NA NA", "25000 NA NA NA downloading 100000", 100000)
        ] {
            let state = makeState(site)
            _ = state.apply("SDFMT hls")
            _ = state.apply("SDSIZE NA NA NA " + sizes)
            let row = DownloadStore.item(from: try #require(state.apply("SDPROG " + progress)))
            #expect(row.estimatedTotal == Int64(estimate))
            #expect(row.videoDownloadPercent == "25%" && !row.rowShowsActivity)
        }
        let unknown = makeState(site)
        let row = DownloadStore.item(from: try #require(unknown.apply("SDPROG 25000 NA NA NA downloading NA")))
        #expect(row.estimatedTotal == nil && row.videoDownloadPercent == nil && row.rowShowsActivity)
    }

    @Test(arguments: ["X", "example.org", "YouTube"])
    func splitTrackEstimatesYieldToRealTransferSizes(_ site: String) throws {
        let state = makeState(site)
        _ = state.apply("SDFMT hls+audio")
        let metadata = try #require(state.apply("SDSIZE NA NA 10000 NA 90000 NA 30 25"))
        #expect(metadata.total == 0 && metadata.estimatedTotal == 100000)
        let video = try #require(state.apply("SDPROG 40000 NA 5 10 downloading 80000"))
        #expect(video.estimatedTotal == 90000)
        let audio = try #require(state.apply("SDPROG 81000 NA 10 10 finished NA"))
        #expect(audio.total == 91000 && audio.estimatedTotal == nil)
        let merged = try #require(state.apply("SDPROG 9100 NA 4 4 finished NA"))
        #expect(merged.total == 90100 && merged.estimatedTotal == nil)
    }
}

extension VideoProgressTests {
    @Test func concurrentFragmentsWaitForAFullSampleWhenMetadataIsAvailable() throws {
        let state = makeState("example.org")
        _ = state.apply("SDFMT hls")
        _ = state.apply("SDSIZE NA NA NA NA NA NA 24 720")
        let early = try #require(state.apply("SDPROG 280000 NA 1 24 downloading 8300000"))
        #expect(early.estimatedTotal == 2160000)
        _ = state.apply("SDPROG 540000 NA 5 24 downloading 2400000")
        let sampled = try #require(state.apply("SDTHUMB NA"))
        #expect(sampled.estimatedTotal == 2400000)
    }

    @MainActor @Test func changingEstimatesNeverRewindOrFinishTheTransfer() throws {
        let state = makeState("example.org")
        _ = state.apply("SDFMT hls")
        _ = state.apply("SDSIZE NA NA NA NA NA NA 10 80")
        let start = try #require(state.apply("SDPROG 25000 NA NA NA downloading 50000"))
        #expect(start.progress == 0.5 && start.estimatedTotal == 50000)
        // 高频刷新会被合并，用下一条元数据事件读取更新后的快照。
        _ = state.apply("SDPROG 30000 NA NA NA downloading 120000")
        let revised = try #require(state.apply("SDTHUMB NA"))
        #expect(revised.progress == 0.5 && revised.estimatedTotal == 120000)
        _ = state.apply("SDPROG 90000 90000 NA NA downloading 120000")
        let exact = try #require(state.apply("SDTHUMB NA"))
        #expect(exact.total == 90000 && exact.estimatedTotal == nil)
        #expect(DownloadStore.item(from: exact).videoDownloadPercent == "99%")
        #expect(state.finish(ok: true).state == .failed)
    }

    @MainActor @Test func splitTracksUseCombinedBytesAndKeepStageLabels() throws {
        let state = makeState("example.org")
        _ = state.apply("SDFMT video+audio")
        _ = state.apply("SDSIZE NA NA 20000 NA 80000 NA NA NA")
        let video = try #require(state.apply("SDPROG 40000 NA 5 10 downloading 80000"))
        #expect(video.progress == 0.4)
        let audio = try #require(state.apply("SDPROG 80000 NA 10 10 finished NA"))
        #expect(audio.progress == 0.8 && audio.total == 100000)
        var row = DownloadStore.item(from: audio)
        row.status = .paused
        #expect(row.videoDownloadPercent == "80%")
        let merge = try #require(state.apply("SDPROG 20000 NA NA NA finished NA"))
        #expect(merge.stage == .merging && merge.progress == 0.99)
        #expect(DownloadStore.item(from: merge).videoDownloadPercent == nil)
    }

    @MainActor @Test func unknownAudioTrackDoesNotTurnVideoBytesIntoAWholeFileSize() throws {
        let state = makeState("example.org")
        _ = state.apply("SDFMT video+audio")
        _ = state.apply("SDSIZE NA NA NA NA NA NA NA NA")
        let audio = try #require(state.apply("SDPROG 80000 NA NA NA finished NA"))
        let row = DownloadStore.item(from: audio)
        #expect(row.total == 0 && row.estimatedTotal == nil)
        #expect(row.videoDownloadPercent == nil && row.rowShowsActivity)
    }

    @MainActor @Test func liveRecordingIgnoresTemporarySegmentTotals() throws {
        let state = makeState("example.org")
        _ = state.apply("SDFMT live")
        _ = state.apply("SDSIZE NA NA NA 42000 NA NA 30 64")
        _ = state.apply("SDISLIVE True")
        _ = state.apply("SDSIZE 50000 NA NA NA NA NA NA NA")
        let job = try #require(state.apply("SDPROG 12000 50000 3 10 downloading 40000"))
        #expect(job.total == 0 && job.estimatedTotal == nil && job.progress == nil)
        let row = DownloadStore.item(from: job)
        #expect(row.downloaded == 12000 && row.videoDownloadPercent == nil && row.rowShowsActivity)
    }

    @MainActor @Test func overallTimeRequiresEveryActiveTaskAndUsesTheSlowest() throws {
        let state = makeState("example.org")
        let video = try #require(state.apply("SDPROG 25000 NA 5 20 downloading 105000"))
        var slow = DownloadStore.item(from: video)
        slow.avgSpeed = 2000
        var fast = slow
        fast.source = .engine("file")
        fast.estimatedTotal = nil
        fast.total = 125000
        fast.avgSpeed = 10000
        #expect(fast.videoDownloadPercent == nil)
        #expect(DownloadStore.completionTime(for: [fast, slow]) == 40)
        slow.total = 65000
        #expect(DownloadStore.completionTime(for: [fast, slow]) == 20)
        slow.total = 0
        slow.estimatedTotal = nil
        #expect(DownloadStore.completionTime(for: [fast, slow]).isInfinite)
        slow.total = 65000
        slow.avgSpeed = 0
        #expect(DownloadStore.completionTime(for: [fast, slow]).isInfinite)
        slow.status = .done
        #expect(DownloadStore.completionTime(for: [fast, slow]) == 10)
        #expect(DownloadStore.completionTime(for: [slow]).isInfinite)
    }
}
