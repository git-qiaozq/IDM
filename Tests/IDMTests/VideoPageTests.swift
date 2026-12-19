import Foundation
import Testing
@testable import IDM

struct VideoPageTests {
    @MainActor @Test func fallbackNamesUseTheActualSite() {
        let samples = [
            ("https://vimeo.com/160158690", "Vimeo 视频"),
            ("https://player.vimeo.com/video/12345?h=example", "Vimeo 视频"),
            ("https://www.xinpianchang.com/a12345678", "新片场视频"),
            ("https://www.bilibili.com/video/BV1xx411c7mD", "B 站视频"),
            ("https://b23.tv/shortID", "B 站视频"),
            ("https://www.douyin.com/video/12345", "抖音视频"),
            ("https://www.xiaohongshu.com/explore/abc", "小红书视频"),
            ("https://www.kuaishou.com/short-video/abc", "快手视频"),
            ("https://weibo.com/12345/abc", "微博视频"),
            ("https://www.ixigua.com/123", "西瓜视频"),
            ("https://www.facebook.com/reel/1234", "Facebook 视频"),
            ("https://www.instagram.com/p/abc", "Instagram 视频")
        ]
        for (raw, expected) in samples {
            #expect(DownloadStore.displayName(raw) == L(expected), "\(raw)")
        }
    }

    @MainActor @Test func filenamesAndBrowserTitlesStayIntact() {
        let store = DownloadStore(startServices: false)
        let model = NewTaskModel(links: ["https://vimeo.com/1234"], headers: [:], name: "My documentary",
                                 store: store)
        #expect(model.title == "My documentary")
        #expect(DownloadStore.displayName("https://vimeo.com/dir/clip.mp4") == "clip.mp4")
        #expect(DownloadStore.displayName("https://vimeo.com/dir/master.m3u8") == "master.m3u8")
        #expect(DownloadStore.displayName("https://example.com/dir/file.zip") == "file.zip")
        #expect(DownloadStore.displayName("https://instagram.com/example") == "example")
        #expect(DownloadStore.displayName("https://live.bilibili.com/") == "live.bilibili.com")
        #expect(VideoSiteRunner.siteName("https://notvimeo.com/video/1234") == "notvimeo.com")
        #expect(VideoSiteRunner.siteName("https://x.com.example.org/status/1234") == "x.com.example.org")
        #expect(VideoSiteRunner.siteName("https://www.xinpianchang.com/a123") == "新片场")
    }

    @MainActor @Test func failedVideoOffersItsOriginalPageWithoutChangingDownloadRouting() throws {
        let url = "https://vimeo.com/1234"
        var job = VideoJob(url: url, title: url, site: "Vimeo", state: .failed, error: "此视频需要登录或相应的观看权限")
        let item = DownloadStore.item(from: job)
        let page = try #require(item.failurePage)
        #expect(page.url.absoluteString == url)
        #expect(page.buttonTitle == String(format: L("在 %@ 打开"), "Vimeo"))
        #expect(item.link.isEmpty && item.linkKey == DownloadStore.linkKey(url))
        #expect(Diagnostics.failureMessage(for: item) != nil)
        job.state = .running
        #expect(DownloadStore.item(from: job).failurePage == nil)
        job.state = .done
        #expect(DownloadStore.item(from: job).failurePage == nil)
    }

    @Test func loginAndVerificationOpenTheRightSite() throws {
        let youtube = try #require(VideoFailurePage(link: "https://youtu.be/abcdefghijk?list=private&si=secret",
                                                   message: "Sign in to confirm you’re not a bot"))
        #expect(youtube.url.absoluteString == "https://www.youtube.com/watch?v=abcdefghijk")
        let bilibili = "https://www.bilibili.com/video/BV1xx411c7mD?p=2"
        #expect(VideoFailurePage(link: bilibili, message: "This video requires sign-in or viewing permissions.")?.url.absoluteString == bilibili)
        #expect(VideoFailurePage(link: bilibili, message: "HTTP Error 403")?.buttonTitle == L("在 B 站打开"))
        #expect(VideoFailurePage(link: "https://www.xinpianchang.com/a1234", message: "Login required")?.buttonTitle
            == String(format: L("在%@打开"), L("新片场")))
        for message in ["Access to the video was refused. It may require signing in, or the link expired",
                        "Access denied. Sign in or refresh the video page and try again.",
                        "视频资源拒绝访问，可能需要登录或链接已过期；请返回网页重新侦测"] {
            #expect(Diagnostics.Cause.classify(message) == .rejected)
            #expect(VideoFailurePage(link: bilibili, message: message, code: "UNCLASSIFIED")?.site == "B 站")
        }
        #expect(VideoFailurePage(link: bilibili, message: "old message", code: "VR-03")?.site == "B 站")
        let custom = VideoFailurePage(link: "https://clips.example.org/watch/1", message: "Authorization failed. Reload page.",
                                      customDomains: ["example.org"])
        #expect(custom?.buttonTitle == L("在浏览器打开"))
    }

    @Test func unrelatedFailuresAndDirectMediaNeverOpenInTheBrowser() {
        let msg = "Login required"
        for link in ["https://vimeo.com.evil.invalid/123", "file:///tmp/run.command", "idm://add?url=a",
                     "https://user:pass@vimeo.com/123", "https://www.youtube.com/playlist?list=secret",
                     "https://vimeo.com/media/master.m3u8?sig=secret", "https://vimeo.com/file.mp4",
                     "https://cdn.example.org/private.mpd", "https://example.org/clip", "ftp://vimeo.com/123"] {
            #expect(VideoFailurePage(link: link, message: msg, customDomains: []) == nil)
        }
        for message in ["已取消下载", "缺少 FFmpeg", "连接超时", "此视频在当前地区不可用", "HTTP Error 429", "DRM protected"] {
            #expect(VideoFailurePage(link: "https://vimeo.com/123", message: message) == nil)
        }
        #expect(VideoFailurePage(link: "https://vimeo.com/123", message: "下载已取消", code: "VR-03") == nil)
    }
}
