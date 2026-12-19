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
}
