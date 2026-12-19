import Foundation

/// 新建任务和字幕预检共用公开播放页。标题与字幕结果互不推断。
actor YouTubePreview {
    static let shared = YouTubePreview()

    struct Page: Sendable {
        var title: String?
        var hasCaptions = false
    }

    private let load: @Sendable (URLRequest) async -> Data?
    private var cache: [String: (page: Page, expires: Date)] = [:]
    private var inFlight: [String: Task<Page, Never>] = [:]

    init(load: @escaping @Sendable (URLRequest) async -> Data? = YouTubePreview.fetch) {
        self.load = load
    }

    static func meaningfulTitle(_ raw: String?) -> String? {
        guard let title = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              !["watch", "shorts", "youtube", "www.youtube.com", "youtu.be", "null", "na"].contains(title.lowercased()),
              !title.lowercased().hasPrefix("http://"), !title.lowercased().hasPrefix("https://") else { return nil }
        return String(title.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).prefix(300))
    }

    /// 只取当前作品的 videoDetails，跳过推荐视频和普通网页标题。
    static func parsePage(_ data: Data, id: String) -> Page {
        guard let html = String(data: data, encoding: .utf8) else { return Page() }
        var page = Page(hasCaptions: VideoSiteRunner.youtubeHTMLHasCaptionTracks(html) == true)
        guard let details = html.range(of: #""videoDetails"\s*:\s*\{"#, options: .regularExpression) else { return page }
        let fields = String(html[details.upperBound...].prefix(1800))
        guard let pattern = try? NSRegularExpression(pattern: #"\A\s*"videoId"\s*:\s*"([^"]+)"\s*,\s*"title"\s*:\s*("(?:\\.|[^"\\])*")"#),
              let match = pattern.firstMatch(in: fields, range: NSRange(fields.startIndex..., in: fields)),
              let idRange = Range(match.range(at: 1), in: fields), fields[idRange] == id,
              let titleRange = Range(match.range(at: 2), in: fields),
              let title = try? JSONDecoder().decode(String.self, from: Data(fields[titleRange].utf8)) else { return Page() }
        page.title = meaningfulTitle(title)
        return page
    }

    static func configuration(for url: URL) -> URLSessionConfiguration {
        let cfg = LocalProxy.configuration(for: url)
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        cfg.timeoutIntervalForRequest = 4
        cfg.timeoutIntervalForResource = 5
        return cfg
    }

    private static func fetch(_ request: URLRequest) async -> Data? {
        guard let url = request.url else { return nil }
        let session = URLSession(configuration: configuration(for: url))
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    func page(for video: YouTubeVideoLink) async -> Page {
        let id = video.id
        if let hit = cache[id], hit.expires > Date() { return hit.page }
        if let task = inFlight[id] { return await task.value }
        let task = Task { [load] in
            var request = URLRequest(url: video.officialURL.appending(queryItems: [URLQueryItem(name: "hl", value: "en")]))
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
            request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
            guard let data = await load(request) else { return Page() }
            return Self.parsePage(data, id: id)
        }
        inFlight[id] = task
        let result = await task.value
        inFlight[id] = nil
        if result.hasCaptions || result.title != nil {
            if cache.count >= 64 { cache.removeAll() }
            cache[id] = (result, Date().addingTimeInterval(300))
        }
        return result
    }

    func title(for video: YouTubeVideoLink) async -> String? {
        if let title = await page(for: video).title { return title }
        guard !Task.isCancelled else { return nil }
        var endpoint = URLComponents(string: "https://www.youtube.com/oembed")
        endpoint?.queryItems = [URLQueryItem(name: "url", value: video.officialURL.absoluteString),
                                URLQueryItem(name: "format", value: "json")]
        struct Metadata: Decodable { let title: String }
        guard let url = endpoint?.url, let data = await load(URLRequest(url: url)),
              let metadata = try? JSONDecoder().decode(Metadata.self, from: data) else { return nil }
        return Self.meaningfulTitle(metadata.title)
    }
}
