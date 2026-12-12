import Foundation
import Testing
@testable import IDM

struct ProxyRouteTests {
    @Test func acceptsOnlyHTTPAddressesWithExplicitPorts() {
        #expect(ProxyRoute.parse(" 127.0.0.1:7890 \n") == .http(host: "127.0.0.1", port: 7890))
        #expect(ProxyRoute.parse("http://proxy.example:3128/")?.address == "proxy.example:3128")
        #expect(ProxyRoute.parse("[::1]:8080")?.arguments == ["--proxy", "http://[::1]:8080"])
        for value in ["", ":80", "localhost", "127.0.0.1:0", "host:65536", "host:-9", "bad host:8080",
                      "host:80/path", "host:80#test", "host:80?test", "http://user:password@host:80",
                      "https://localhost:8080", "socks5://127.0.0.1:7890", "a..b:80", "local%2Ehost:80"] {
            #expect(ProxyRoute.parse(value) == nil, "\(value)")
        }
    }

    @Test func routesArbitraryPublicWebsitesWithoutDNSLookup() {
        for host in ["x.com", "API.X.COM", "cdn.syndication.twimg.com", "video.twimg.com", "t.co",
                     "youtube.com", "youtu.be", "i.ytimg.com", "rr1.googlevideo.com", "youtubei.googleapis.com",
                     "facebook.com", "www.instagram.com", "vimeo.com", "github.com", "api.github.com",
                     "cdn.example.org", "api.mypikpak.com", "huggingface.co", "api.openai.com", "release-assets.githubusercontent.com",
                     "10.example.com", "192.168.example.net", "bilibili.com.example.org", "notbaidu.com",
                     "172.15.255.255", "172.32.0.1", "8.8.8.8", "[2606:4700:4700::1111]"] {
            let link = "https://\(host)/media.m3u8"
            #expect(LocalProxy.isOverseas(link), "\(host)")
        }
        #expect(LocalProxy.isOverseas("http://example.org:8080/"))
    }

    @Test func bypassesLocalAndDomesticHostsEvenWithCustomProxy() throws {
        let name = "ProxyRouteTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("custom", forKey: ProxyRoute.modeKey)
        defaults.set("127.0.0.1:7890", forKey: ProxyRoute.addressKey)
        for host in ["LOCALHOST.", "dev.localhost", "nas", "nas.local", "files.lan", "corp.internal", "files.home.arpa",
                     "127.0.0.1", "10.1.2.3", "127.1", "192.168.1.1", "172.16.0.1", "172.31.255.254", "169.254.1.2",
                     "100.64.1.2", "100.127.1.1", "[::1]", "[::]", "[fd01::3]", "[fc00::4]", "[fe80::1%25en0]",
                     "[::ffff:10.0.0.1]", "[::ffff:192.168.1.2]", "PAN.BAIDU.COM.", "a.gov.cn", "www.bilibili.com",
                     "www.douyin.com", "v.douban.com", "movie.douban.com", "api.deepseek.com", "www.xinpianchang.com",
                     "dashscope.aliyuncs.com", "b23.tv", "mp.weixin.qq.com", "www.xiaohongshu.com"] {
            let link = "http://\(host):8000/?source=https://github.com"
            #expect(!LocalProxy.isOverseas(link), "\(host)")
            let policy = ProxyRoute.resolve(for: link, defaults: defaults)
            #expect(policy == .direct, "\(host)")
            #expect(policy.engineRequest["mode"] as? String == "none")
            #expect(policy.sessionDictionary["HTTPEnable"] as? Int == 0)
            #expect(policy.arguments == ["--proxy", ""])
        }
    }

    @Test func nonWebProtocolsNeverGetAnHTTPProxy() {
        for link in ["magnet:?xt=urn:btih:xyz", "ed2k://file/", "file:///tmp/example.torrent", "ftp://x.com/file",
                     "idm://add", "shandian://add", "invalid", "http://", "https://example.com@127.0.0.1"] {
            #expect(!LocalProxy.isOverseas(link))
            #expect(ProxyRoute.resolve(for: link) == .direct)
            #expect(LocalProxy.engineRequest(for: link)?["host"] == nil)
        }
    }

    @Test func extensionUsesPerRequestProxyWithoutChangingTaskOptions() throws {
        let name = "ProxyRouteTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("custom", forKey: "videoProxy.mode")
        defaults.set("localhost:9898", forKey: "videoProxy.address")
        let data = Data(#"{"reqs":[{"req":{"url":"https://github.com/file"},"opts":{"name":"archive"}},{"req":{"url":"https://a.com.cn/file"}},{"req":{"url":"magnet:?xt=urn:btih:1"}}]}"#.utf8)
        let routed = Gateway.routedEngineBody(method: "POST", path: "/api/v1/tasks/batch", body: data, defaults: defaults)
        let payload = try #require(JSONSerialization.jsonObject(with: routed) as? [String: Any])
        let batch = try #require(payload["reqs"] as? [[String: Any]])
        let requests = batch.compactMap { $0["req"] as? [String: Any] }
        try #require(requests.count == 3)
        #expect((requests[0]["proxy"] as? [String: String])?["host"] == "localhost:9898")
        #expect((batch[0]["opts"] as? [String: String])?["name"] == "archive")
        #expect((requests[1]["proxy"] as? [String: String])?["mode"] == "none")
        #expect(requests[2]["proxy"] == nil)
        #expect(Gateway.routedEngineBody(method: "PUT", path: "/api/v1/config", body: data, defaults: defaults) == data)
    }

    @Test func changesApplyImmediatelyToEveryTransport() throws {
        let name = "ProxyRouteTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        func route(_ link: String) -> ProxyRoute {
            ProxyRoute.resolve(for: link, defaults: defaults, system: { ("system.proxy", 3128) })
        }
        let x = "https://x.com/test/status/1"
        let youtube = "https://youtu.be/test"
        #expect(route(x).arguments == ["--proxy", "http://system.proxy:3128"])
        #expect(ProxyRoute.resolve(for: youtube, defaults: defaults, system: { nil }).arguments == [])

        defaults.set("custom", forKey: ProxyRoute.modeKey)
        defaults.set("127.0.0.1:7890", forKey: ProxyRoute.addressKey)
        for link in [x, youtube, "https://video.twimg.com/test.mp4", "https://rr.googlevideo.com/v",
                     "https://www.instagram.com/reel/id", "https://vimeo.com/1", "http://external.example.org/clip",
                     "https://api.github.com", "https://user.mypikpak.com", "https://huggingface.co/model",
                     "https://gh-proxy.com/https://github.com/example/tool/releases/download/v1/test.zip"] {
            let policy = route(link)
            #expect(policy.arguments == ["--proxy", "http://127.0.0.1:7890"])
            #expect(policy.sessionDictionary["HTTPSProxy"] as? String == "127.0.0.1")
            #expect(policy.sessionDictionary["HTTPSPort"] as? Int == 7890)
            #expect(policy.sessionDictionary["HTTPEnable"] as? Int == 1)
            #expect(policy.engineRequest["mode"] as? String == "custom")
            #expect(policy.engineRequest["host"] as? String == "127.0.0.1:7890")
        }
        defaults.set("http://localhost:9090", forKey: ProxyRoute.addressKey)
        #expect(route(x).arguments == ["--proxy", "http://localhost:9090"])
        #expect(route("https://www.bilibili.com/") == .direct)
        defaults.set("direct", forKey: ProxyRoute.modeKey)
        let direct = route("https://www.instagram.com/")
        #expect(direct.arguments == ["--proxy", ""])
        #expect(direct.sessionDictionary["HTTPSEnable"] as? Int == 0)
        #expect(direct.engineRequest["mode"] as? String == "none")
        defaults.set("system", forKey: ProxyRoute.modeKey)
        #expect(route(x).arguments == ["--proxy", "http://system.proxy:3128"])
    }
}
