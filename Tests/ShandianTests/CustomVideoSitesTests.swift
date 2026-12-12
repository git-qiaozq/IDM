import Foundation
import Testing
@testable import Shandian

struct CustomVideoSitesTests {
    @Test func normalizesPastedPagesAndStoresOnlyDomains() {
        let result = CustomVideoSites.parse("""
            https://www.Example.org:8443/watch?id=123#clip
            media.example.net

            EXAMPLE.ORG.
            https://media.example.net/watch
            https://m.youtube.com/watch?v=abc
            """)
        #expect(result.invalidLines.isEmpty)
        #expect(result.domains == ["example.org", "media.example.net"])
        #expect(result.text == "example.org\nmedia.example.net")
        #expect(result.skipped == 3)
        #expect(CustomVideoSites.parse(" \n \r\n").text.isEmpty)
        #expect(CustomVideoSites.domain(from: "https://例子.测试/视频") == "xn--fsqu00a.xn--0zwm56d")
    }

    @Test func invalidLinesKeepOriginalLineNumbers() {
        let result = CustomVideoSites.parse("example.org\r\n\r\nftp://media.example.org\r\nbad url\r\nhttps://user:pass@video.example.org")
        #expect(result.invalidLines == [3, 4, 5])
        for input in ["", "com", ".org", "a..org", "127.0.0.1:8080", "[::1]", "example.org:65536",
                      "example.org:-2", "file:///tmp/demo.mp4", "https://-bad.example.com",
                      "*.example.com", "bad*.example.org", "a.com,b.net", "https://user@example.org"] {
            #expect(CustomVideoSites.domain(from: input) == nil, "\(input)")
        }
    }

    @Test func routesOnlyMatchingPagesPreservingBuiltInsAndFiles() {
        let domains = ["example.org", "video.example.net"]
        func kind(_ url: String) -> LinkKind? { LinkKind.of(url, customDomains: domains) }
        #expect(kind("https://example.org/watch?x=1") == .videoSite)
        #expect(kind("http://WWW.EXAMPLE.ORG./watch.html") == .videoSite)
        #expect(kind("https://a.video.example.net/play/123") == .videoSite)
        #expect(kind("https://example.net/") == .http)
        #expect(kind("https://notexample.org/watch") == .http)
        #expect(kind("https://example.org.other.net/watch") == .http)
        #expect(kind("https://outside.net/?url=https://example.org/") == .http)
        #expect(kind("https://example.org/files/movie.MP4?token=value") == .http)
        #expect(kind("https://example.org/download.zip") == .http)
        #expect(kind("https://example.org/data.torrent") == .torrentFile)
        #expect(kind("https://example.org/playlist.m3u8") == .videoSite)
        #expect(kind("ftp://example.org/archive") == .http)
        #expect(kind("magnet:?xt=urn:btih:123") == .magnet)
        #expect(kind("https://x.com/name/status/123") == .videoSite)
        #expect(kind("https://x.com/name") == .http)
        #expect(LinkKind.of("https://example.org/watch", customDomains: []) == .http)
        #expect(LinkKind.of("https://x.com/home", customDomains: ["x.com"]) == .http)
    }

    @Test func fullExtensionOnlyChecksPageHosts() {
        let path = "/extension/custom-video-site"
        #expect(Gateway.allowsExtensionRequest(origin: Gateway.extensionOrigin, method: "POST", path: path))
        for origin in [Gateway.chromeStoreOrigin, Gateway.edgeStoreOrigin, "https://example.org"] {
            #expect(!Gateway.allowsExtensionRequest(origin: origin, method: "POST", path: path))
        }
        #expect(CustomVideoSites.isPage(host: "www.example.org", pathExtension: "html", domains: ["example.org"]))
        #expect(!CustomVideoSites.isPage(host: "www.example.org", pathExtension: "MP4", domains: ["example.org"]))
        #expect(!CustomVideoSites.isPage(host: "www.example.org", pathExtension: "m3u8", domains: ["example.org"]))
    }
}
