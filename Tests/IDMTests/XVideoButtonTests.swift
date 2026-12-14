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
}
