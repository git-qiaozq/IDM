import Testing
@testable import IDM

struct XVideoButtonTests {
    @Test func onlyFullExtensionCanStartOneSpecificXVideo() {
        let post = "https://x.com/example/status/2128537845342130452"
        let target = post + "/video/2"
        let path = "/extension/add"
        func allowed(_ link: String) -> Bool {
            Gateway.allowsXVideoButton(origin: Gateway.extensionOrigin, path: path, url: link)
        }
        #expect(allowed(target))
        #expect(allowed("https://x.com/i/status/123/video/1"))
        #expect(LinkKind.of(target) == .videoSite)
        #expect(LinkKind.xStatusID(target) == "2128537845342130452")
        for origin in [Gateway.chromeStoreOrigin, Gateway.edgeStoreOrigin, "https://x.com"] {
            #expect(!Gateway.allowsXVideoButton(origin: origin, path: path, url: target))
        }
        #expect(!Gateway.allowsXVideoButton(origin: Gateway.extensionOrigin, path: "/extension/batch", url: target))
        for link in [post, "https://x.com/home", post + "/video/0", post + "/photo/1",
                     target + "?x=1", target + "/more", "https://x.com.example.org/a/status/123/video/1",
                     "https://example.org/proxy/https://x.com/a/status/123/video/1",
                     "https://user@x.com/a/status/123/video/1", "http://x.com/a/status/123/video/1",
                     "https://x.com/a/status/not-a-post/video/1", "https://x.com/a/status/2/video/-1"] {
            #expect(!allowed(link))
        }
    }
}

extension XVideoButtonTests {
    @MainActor @Test func hoverAlwaysPresentsTheSelectedVideoBeforeStarting() throws {
        let store = DownloadStore(startServices: false)
        let url = "https://x.com/example/status/123/video/2"
        let headers = ["Referer": url]
        var presented: NewTaskModel?
        store.requestXButtonVideo(url, headers: headers) { presented = $0 }
        let model = try #require(presented)
        #expect(model.fromXButton && model.single && model.kind == .videoSite)
        #expect(model.links == [url] && model.headers == headers)
        #expect(store.items.isEmpty)
        model.video.maxHeight = 720
        model.video.audioOnly = true
        model.cancel()
        #expect(store.items.isEmpty)
    }

    private func makeState() -> JobState {
        JobState(VideoJob(url: "https://x.com/example/status/123/video/2", title: "test", site: "X"))
    }

    @MainActor @Test func fragmentsShowEstimatedSizeAndDeterminateProgress() throws {
        let state = makeState()
        _ = state.apply("SDFMT hls")
        _ = state.apply("SDSIZE NA NA NA NA NA NA NA NA")
        let job = try #require(state.apply("SDPROG 25000 NA 5 20 downloading 105000"))
        let item = DownloadStore.item(from: job)
        #expect(job.total == 0 && item.estimatedTotal == 105000)
        #expect(item.rowProgressFraction == 0.25 && item.xDownloadPercent == "25%")
        #expect(!item.rowShowsActivity)
        let next = try #require(state.apply("SDFMT mp4"))
        #expect(next.estimatedTotal == nil && next.progress == nil)
        let exact = try #require(state.apply("SDPROG 20000 80000 NA NA downloading 91000"))
        #expect(exact.total == 80000 && exact.estimatedTotal == nil)
        #expect(DownloadStore.item(from: exact).xDownloadPercent == "25%")
    }

    @MainActor @Test func fallbackUsesMetadataOrCompletedFragmentsAndKeepsUnknownSizesUnknown() throws {
        for (sizes, progress, estimate) in [
            ("88000 NA NA NA NA", "22000 NA NA NA downloading NA", 88000),
            ("NA NA NA 10 80", "25000 NA NA NA downloading NA", 100000),
            ("NA NA NA NA NA", "25000 NA 5 20 downloading NA", 100000),
            ("NA NA NA NA NA", "25000 NA NA NA downloading 100000", 100000)
        ] {
            let state = makeState()
            _ = state.apply("SDFMT hls")
            _ = state.apply("SDSIZE NA NA NA " + sizes)
            let row = DownloadStore.item(from: try #require(state.apply("SDPROG " + progress)))
            #expect(row.estimatedTotal == Int64(estimate))
            #expect(row.xDownloadPercent == "25%" && !row.rowShowsActivity)
        }
        let unknown = makeState()
        let row = DownloadStore.item(from: try #require(unknown.apply("SDPROG 25000 NA NA NA downloading NA")))
        #expect(row.estimatedTotal == nil && row.xDownloadPercent == nil && row.rowShowsActivity)
    }

    @Test func splitTrackEstimatesYieldToRealTransferSizes() throws {
        let state = makeState()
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
