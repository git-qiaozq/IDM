import Foundation
import Testing
@testable import IDM

struct YouTubePreviewTests {
    @Test func readsTheCurrentTitleAndRejectsPlaceholders() {
        let payload = #"<script>var ytInitialPlayerResponse = {"videoDetails":{"videoId":"abcdef12345","title":"A \"real\" title \u00b7 你好","lengthSeconds":"42"}}</script>"#
        #expect(YouTubePreview.parsePage(Data(payload.utf8), id: "abcdef12345").title == "A \"real\" title · 你好")
        #expect(YouTubePreview.parsePage(Data(payload.utf8), id: "anotherID99").title == nil)
        let other = #"<title>watch</title><script>{"title":"Other recommendation"}</script>"#
        #expect(YouTubePreview.parsePage(Data(other.utf8), id: "abcdef12345").title == nil)
        for sample in ["watch", " Shorts ", "https://youtube.com/watch?v=abcdef12345", "youtube", "null", ""] {
            #expect(YouTubePreview.meaningfulTitle(sample) == nil)
        }
        #expect(YouTubePreview.meaningfulTitle(" A title\nfrom the browser ") == "A title from the browser")
    }

    private actor Requests {
        var urls: [URL] = []
        func respond(_ request: URLRequest) -> Data? {
            guard let url = request.url else { return nil }
            urls.append(url)
            if url.path == "/oembed" { return Data(#"{"title":"A real title","author_name":"An author"}"#.utf8) }
            return Data(#"var ytInitialPlayerResponse = {"playabilityStatus":{"status":"OK"}};"#.utf8)
        }
    }

    @MainActor @Test func metadataFallbackUsesOnlyTheVideoIdentifier() async throws {
        let store = DownloadStore(startServices: false)
        let tracker = Requests()
        let preview = YouTubePreview { await tracker.respond($0) }
        let model = NewTaskModel(links: ["https://www.youtube.com/watch?v=abcdef12345&list=private&si=secret"],
                                 headers: ["Cookie": "private=test"], name: "watch", store: store)
        #expect(model.title == L("YouTube 视频"))
        #expect(model.offersSubtitleChoices && model.canRequestOriginalSubtitle)
        await model.checkVideoTitle(using: preview)
        #expect(model.title == "A real title")
        let urls = await tracker.urls
        #expect(urls.map(\.path) == ["/watch", "/oembed"])
        for url in urls {
            #expect(url.host == "www.youtube.com")
            #expect(!url.absoluteString.contains("private") && !url.absoluteString.contains("secret"))
            let cfg = YouTubePreview.configuration(for: url)
            #expect(cfg.httpCookieStorage == nil && !cfg.httpShouldSetCookies && cfg.urlCredentialStorage == nil)
            let expected = LocalProxy.sessionDictionary(for: url.absoluteString)
            #expect(NSDictionary(dictionary: cfg.connectionProxyDictionary ?? [:]).isEqual(to: expected))
        }
    }

    @MainActor @Test func explicitOrChangedTitleWinsEvenWhenItMatchesThePlaceholder() async {
        let store = DownloadStore(startServices: false)
        let tracker = Requests()
        let preview = YouTubePreview { await tracker.respond($0) }
        let links = ["https://youtu.be/abcdef12345"]
        let named = NewTaskModel(links: links, headers: [:], name: L("YouTube 视频"), store: store)
        await named.checkVideoTitle(using: preview)
        #expect(named.title == L("YouTube 视频"))
        let edited = NewTaskModel(links: links, headers: [:], name: nil, store: store)
        edited.title = L("YouTube 视频")
        await edited.checkVideoTitle(using: preview)
        #expect(edited.title == L("YouTube 视频"))
        #expect(await tracker.urls.isEmpty)
    }

    @Test func incompletePageChecksDownloaderAgainAndOnlyCachesSuccess() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appendingPathComponent("probe")
        let script = #"""
        #!/bin/sh
        cd "$(dirname "$0")" || exit 1
        case " $* " in *" --cookies "*|*"private=test"*|*" --add-header "*) exit 1;; esac
        case " $* " in *" --simulate "*" --dump-json "*) ;; *) exit 1;; esac
        if [ -f calls ]; then echo '{"subtitles":{"en":[{}]}}'; else echo '{"subtitles":{}}'; fi
        echo call >> calls
        """#
        try Data(script.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
        let runner = VideoSiteRunner(downloader: { bin.path }, ffmpegPath: { nil })
        let tracker = Requests()
        let preview = YouTubePreview { await tracker.respond($0) }
        let id = String(UUID().uuidString.prefix(11))
        func probe() async -> Bool? {
            await runner.checkSubtitles(for: "https://youtu.be/" + id, headers: ["Cookie":"private=test"],
                                        acceptAdditionalLanguages: true, youtubePreview: preview)
        }
        #expect(await probe() == false)
        #expect(await probe() == true)
        #expect(await probe() == true)
        #expect(try String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8) == "call\ncall\n")
    }

    @Test func pageWithTracksSkipsTheDownloaderAndSharesTheTitle() async throws {
        let video = try #require(YouTubeVideoLink("https://youtu.be/pageTrack01"))
        let preview = YouTubePreview { _ in
            Data(#"var ytInitialPlayerResponse = {"videoDetails":{"videoId":"pageTrack01","title":"Title"},"captionTracks":[{"languageCode":"en"}]};"#.utf8)
        }
        let runner = VideoSiteRunner(downloader: { nil })
        #expect(await runner.checkSubtitles(for: video.downloadInput, headers: [:], youtubePreview: preview) == true)
        #expect(await preview.title(for: video) == "Title")
    }
}
