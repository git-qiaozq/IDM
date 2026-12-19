import Foundation

/// 失败行只保留用户能主动打开的网页，不把播放地址或请求头交给浏览器。
struct VideoFailurePage: Equatable {
    let url: URL
    let site: String?

    var buttonTitle: String {
        guard let site else { return L("在浏览器打开") }
        if site == "B 站" { return L("在 B 站打开") }
        let format = site.first?.isASCII == true ? L("在 %@ 打开") : L("在%@打开")
        return String(format: format, L(site))
    }

    init?(link: String, message: String, code: String? = nil, customDomains: [String]? = nil) {
        guard !Diagnostics.isCancellation(message) else { return nil }
        let recorded = Diagnostics.Cause.knownCode(code)
        let cause = recorded.flatMap { $0 == .unknown ? nil : $0 } ?? Diagnostics.Cause.classify(message)
        switch cause {
        case .age, .privateVideo, .members, .login, .bot, .verification, .permission, .rejected: break
        default:
            guard JobState.needsPageReload(message) || message.contains("未能验证当前会话")
                    || message.localizedCaseInsensitiveContains("could not verify this session") else { return nil }
        }

        guard let page = URL(string: link), let host = page.host?.lowercased(), !host.isEmpty,
              page.user == nil, page.password == nil, ["https", "http"].contains(page.scheme?.lowercased() ?? ""),
              !link.contains("\\"), !link.contains(where: \.isWhitespace),
              !CustomVideoSites.fileTypes.contains(page.pathExtension.lowercased()),
              page.pathExtension.lowercased() != "torrent",
              LinkKind.of(link, customDomains: customDomains) == .videoSite else { return nil }
        let name = VideoSiteRunner.siteName(link)
        if name == "YouTube" {
            guard let video = YouTubeVideoLink(link) else { return nil }
            url = video.officialURL
        } else {
            url = page
        }
        site = name == host ? nil : name
    }
}
