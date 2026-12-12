import Foundation
import CryptoKit

/// 用户只保存域名。浏览器扩展询问某个主机是否匹配，无需复制整份名单。
enum CustomVideoSites {
    static let key = "customVideoDomains"

    struct List {
        var domains: [String] = []
        var invalidLines: [Int] = []
        var skipped = 0
        var text: String { domains.joined(separator: "\n") }
    }

    private static let builtIn = LinkKind.videoHosts + [
        "x.com", "twitter.com", "facebook.com", "fb.watch", "instagram.com", "movie.douban.com"
    ]
    private static let fileTypes = LinkKind.fileExtensions.union([
        "pdf", "jpg", "jpeg", "png", "gif", "webp", "svg", "avif", "mpd", "m3u8", "m4s", "cmfv", "cmfa",
        "wav", "ogg", "flac", "m4a", "m4v", "webm", "srt", "vtt", "ass", "css", "js", "json", "xml", "txt"
    ])
    private static func matches(_ host: String, in domains: [String]) -> Bool {
        domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// 接受裸域名和 HTTP(S) 网页链接，丢弃路径、端口、查询和片段。只去掉 www，其余子域保持原样。
    static func domain(from input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("\\"), !value.contains(where: \.isWhitespace) else { return nil }
        let raw = value.contains("://") ? value : "https://" + value
        guard let parts = URLComponents(string: raw), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https", parts.user == nil, parts.password == nil,
              (1...65535).contains(parts.port ?? 443), var host = parts.url?.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, labels.count >= 2,
              labels.last?.contains(where: \.isLetter) == true,
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && !label.hasPrefix("-") && !label.hasSuffix("-")
                      && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return host
    }

    static func parse(_ text: String) -> List {
        var result = List()
        var seen = Set<String>()
        for (index, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            if line.allSatisfy(\.isWhitespace) { continue }
            guard let host = domain(from: String(line)) else {
                result.invalidLines.append(index + 1)
                continue
            }
            if matches(host, in: builtIn) || !seen.insert(host).inserted {
                result.skipped += 1
            } else {
                result.domains.append(host)
            }
        }
        return result
    }

    static var saved: [String] {
        (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "\n").map(String.init)
    }

    /// 自动显示悬浮按钮时，完整版扩展在内存中匹配摘要，不向本机网关提交其他标签页的网址。
    static func fingerprints(_ domains: [String]) -> [String] {
        domains.map { Data(SHA256.hash(data: Data($0.utf8))).base64EncodedString() }
    }

    static func isPage(_ raw: String) -> Bool {
        guard let url = URL(string: raw), let host = url.host, url.user == nil, url.password == nil,
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return false }
        return isPage(host: host, pathExtension: url.pathExtension)
    }

    /// 自定义名单只接管网页。文件直链、种子、流媒体清单和内置站点保留原有分流。
    static func isPage(host: String, pathExtension: String, domains: [String]? = nil) -> Bool {
        let sites = domains ?? saved
        guard !sites.isEmpty, !fileTypes.contains(pathExtension.lowercased()) else { return false }
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        return matches(name, in: sites) && !matches(name, in: builtIn)
    }
}
