import Foundation
import Testing
@testable import Shandian

struct VideoProxyTests {
    @Test func acceptsOnlyHTTPAddressesWithExplicitPorts() {
        #expect(VideoProxy.parse(" 127.0.0.1:7890 \n") == .http(host: "127.0.0.1", port: 7890))
        #expect(VideoProxy.parse("http://proxy.example:3128/")?.address == "proxy.example:3128")
        #expect(VideoProxy.parse("[::1]:8080")?.arguments == ["--proxy", "http://[::1]:8080"])
        for value in ["", ":80", "localhost", "127.0.0.1:0", "host:65536", "host:-9", "bad host:8080",
                      "host:80/path", "host:80#test", "host:80?test", "http://user:password@host:80",
                      "https://localhost:8080", "socks5://127.0.0.1:7890", "a..b:80", "local%2Ehost:80"] {
            #expect(VideoProxy.parse(value) == nil, "\(value)")
        }
    }

    @Test func matchesWebAndMediaDomainsOnly() {
        for host in ["x.com", "API.X.COM", "mobile.twitter.com", "cdn.syndication.twimg.com", "video.twimg.com",
                     "t.co", "youtube.com", "m.youtube.com", "youtu.be", "www.youtube-nocookie.com", "i.ytimg.com",
                     "rr1.googlevideo.com", "youtubei.googleapis.com", "youtube.googleapis.com", "x.com."] {
            #expect(VideoProxy.route(for: "https://\(host)/watch") != nil)
        }
        for link in ["https://notx.com", "https://notyoutube.com", "https://youtube.com.example.org/",
                     "https://x.com@outside.example", "https://www.bilibili.com/video/1", "https://github.com",
                     "https://maps.googleapis.com", "magnet:?xt=urn:btih:xyz", "ftp://x.com/file", "invalid"] {
            #expect(VideoProxy.route(for: link) == nil)
        }
    }

    @Test func changesApplyImmediatelyToEveryTransport() throws {
        let name = "VideoProxyTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        func route(_ link: String) throws -> VideoProxy {
            try #require(VideoProxy.route(for: link, defaults: defaults, system: { ("system.proxy", 3128) }))
        }
        let x = "https://x.com/test/status/1"
        let youtube = "https://youtu.be/test"
        #expect(try route(x).arguments == ["--proxy", "http://system.proxy:3128"])
        #expect(VideoProxy.route(for: youtube, defaults: defaults, system: { nil })?.arguments == [])

        defaults.set("custom", forKey: VideoProxy.modeKey)
        defaults.set("127.0.0.1:7890", forKey: VideoProxy.addressKey)
        for link in [x, youtube, "https://video.twimg.com/test.mp4", "https://rr.googlevideo.com/v"] {
            let policy = try route(link)
            #expect(policy.arguments == ["--proxy", "http://127.0.0.1:7890"])
            #expect(policy.sessionDictionary["HTTPSProxy"] as? String == "127.0.0.1")
            #expect(policy.sessionDictionary["HTTPSPort"] as? Int == 7890)
            #expect(policy.sessionDictionary["HTTPEnable"] as? Int == 1)
            #expect(policy.engineRequest["mode"] as? String == "custom")
            #expect(policy.engineRequest["host"] as? String == "127.0.0.1:7890")
        }
        defaults.set("http://localhost:9090", forKey: VideoProxy.addressKey)
        #expect(try route(x).arguments == ["--proxy", "http://localhost:9090"])
        #expect(VideoProxy.route(for: "https://www.bilibili.com/", defaults: defaults) == nil)
        defaults.set("direct", forKey: VideoProxy.modeKey)
        let direct = try route(youtube)
        #expect(direct.arguments == ["--proxy", ""])
        #expect(direct.sessionDictionary["HTTPSEnable"] as? Int == 0)
        #expect(direct.engineRequest["mode"] as? String == "none")
        defaults.set("system", forKey: VideoProxy.modeKey)
        #expect(try route(x).arguments == ["--proxy", "http://system.proxy:3128"])
    }
}
