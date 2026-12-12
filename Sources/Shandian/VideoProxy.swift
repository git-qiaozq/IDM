import Foundation

/// X 和 YouTube 的页面、接口与媒体使用同一策略。其他链接返回 nil，保留原有分流。
enum VideoProxy: Equatable, Sendable {
    enum Mode: String { case system, custom, direct }
    static let modeKey = "videoProxy.mode"
    static let addressKey = "videoProxy.address"
    private static let local = VideoProxy.http(host: "127.0.0.1", port: 7890)
    static let defaultAddress = local.address!

    case automatic
    case direct
    case http(host: String, port: Int)

    private static let domains = [
        "x.com", "twitter.com", "twimg.com", "t.co",
        "youtube.com", "youtu.be", "youtube-nocookie.com", "ytimg.com",
        "googlevideo.com", "youtubei.googleapis.com", "youtube.googleapis.com",
    ]

    static func route(for link: String, defaults: UserDefaults = .standard,
                      system: () -> (host: String, port: Int)? = LocalProxy.configuredHTTPEndpoint) -> Self? {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", var host = url.host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        guard domains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }

        switch Mode(rawValue: defaults.string(forKey: modeKey) ?? "") ?? .system {
        case .system:
            guard let endpoint = system() else { return .automatic }
            return .http(host: endpoint.host, port: endpoint.port)
        case .custom:
            // 界面只保存有效地址。旧偏好损坏时仍使用本机代理，避免静默改成直连。
            return parse(defaults.string(forKey: addressKey) ?? "") ?? local
        case .direct:
            return .direct
        }
    }

    /// 只允许一个 HTTP 主机与显式端口，避免把密码、路径等写入偏好或进程参数。
    static func parse(_ input: String) -> Self? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = value.contains("://") ? value : "http://" + value
        guard !value.contains("%"), !value.contains("\\"),
              let parts = URLComponents(string: url), parts.scheme?.lowercased() == "http",
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let port = parts.port, (1...65535).contains(port),
              let host = parts.host, !host.isEmpty else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") {
            let ip = String(host.dropFirst().dropLast())
            var bytes = in6_addr()
            guard inet_pton(AF_INET6, ip, &bytes) == 1 else { return nil }
            return .http(host: ip, port: port)
        }
        guard host.count <= 253, host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
            (1...63).contains($0.count) && !$0.hasPrefix("-") && !$0.hasSuffix("-")
                && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        return .http(host: host, port: port)
    }

    var address: String? {
        guard case .http(let host, let port) = self else { return nil }
        let name = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return "\(name):\(port)"
    }

    var arguments: [String] {
        if let address { return ["--proxy", "http://" + address] }
        // 明确清空 yt-dlp 继承的代理，仍允许系统底层路由（包括 TUN）接管。
        return self == .direct ? ["--proxy", ""] : []
    }

    var sessionDictionary: [AnyHashable: Any] {
        switch self {
        case .automatic: return [:]
        case .direct:
            return ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
                    "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0]
        case .http(let host, let port):
            return ["HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
                    "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port]
        }
    }

    var engineRequest: [String: Any] {
        guard let address else { return ["mode": "none"] }
        return ["mode": "custom", "scheme": "http", "host": address, "usr": "", "pwd": ""]
    }

    func canReach(_ url: URL) async -> Bool {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = sessionDictionary
        config.timeoutIntervalForResource = 8
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        return (200..<400).contains(http.statusCode)
    }
}
