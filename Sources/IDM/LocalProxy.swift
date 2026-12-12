import Foundation
import Darwin

/// 只看请求的域名或 IP 字面量，不在本机预解析公网域名。BT 使用独立的内核设置。
enum LocalProxy {
    static func configuredHTTPEndpoint() -> (host: String, port: Int)? {
        let sys = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:]
        for protocolName in ["HTTPS", "HTTP"] {
            if (sys[protocolName + "Enable"] as? Int) == 1,
               let host = sys[protocolName + "Proxy"] as? String, !host.isEmpty,
               let port = sys[protocolName + "Port"] as? Int, (1...65535).contains(port) {
                return (host, port)
            }
        }
        return nil
    }

    /// 按域名后缀匹配，未收录的公网域名由代理客户端继续分流。
    static let domesticSuffixes = [
        "cn", "xn--fiqs8s", "xn--fiqz9s", "baidu.com", "bdstatic.com", "bcebos.com", "baidupcs.com", "aliyun.com", "aliyuncs.com", "alicdn.com", "aliyundrive.com", "alipan.com",
        "quark.cn", "qq.com", "gtimg.com", "myqcloud.com", "tencent-cloud.com", "weiyun.com", "163.com", "126.net", "netease.com",
        "bilibili.com", "bilivideo.com", "bilivideo.cn", "hdslb.com", "b23.tv", "weibo.com", "sinaimg.cn", "sina.com",
        "douyin.com", "douyinvod.com", "douyincdn.com", "zjcdn.com", "amemv.com", "snssdk.com", "ixigua.com", "bytedance.com", "byteimg.com", "volces.com", "xiaohongshu.com", "xhscdn.com",
        "kuaishou.com", "kwaicdn.com", "kwimgs.com", "yximgs.com", "iqiyi.com", "youku.com", "mgtv.com", "sohu.com", "xunlei.com", "115.com", "123pan.com", "lanzou.com", "lanzoui.com",
        "huaweicloud.com", "myhuaweicloud.com", "ctyun.cn", "jd.com", "taobao.com", "tmall.com", "zhihu.com", "csdn.net", "gitee.com",
        "dytt89.com", "btsj6.com", "douban.com", "doubanio.com", "xinpianchang.com", "xinpianchangstatic.com",
        "deepseek.com", "volcengine.com", "feishu.net", "feishucdn.com", "bytecdn.com", "ucweb.com", "tencent.com",
    ]

    /// 请求根本没连上（不是服务器拒绝）：境外服务多半是当前网络访问不到
    nonisolated static func isUnreachable(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost,
                .secureConnectionFailed, .notConnectedToInternet].contains(error.code)
    }

    private static let localSuffixes = ["localhost", "local", "localdomain", "lan", "internal", "home.arpa", "corp", "intranet"]

    private static func localIPv4(_ a: UInt8, _ b: UInt8) -> Bool {
        a == 0 || a == 10 || a == 127 || a >= 224 || (a == 100 && (64...127).contains(b))
            || (a == 169 && b == 254) || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
    }

    /// 先识别数字地址，避免把 10.example.org 一类公网域名误判为内网。
    private static func isLocal(_ host: String) -> Bool {
        var v4 = in_addr()
        if inet_aton(host, &v4) == 1 {
            return withUnsafeBytes(of: v4) { localIPv4($0[0], $0[1]) }
        }
        if host.contains(":") {
            let ip = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).prefix { $0 != "%" }
            var v6 = in6_addr()
            guard inet_pton(AF_INET6, String(ip), &v6) == 1 else { return true }
            return withUnsafeBytes(of: v6) { b in
                if b.prefix(10).allSatisfy({ $0 == 0 }) && b[10] == 255 && b[11] == 255 {
                    return localIPv4(b[12], b[13])
                }
                return b.prefix(12).allSatisfy { $0 == 0 } || b[0] & 0xfe == 0xfc
                    || (b[0] == 0xfe && b[1] & 0xc0 == 0x80) || b[0] == 0xff
            }
        }
        return !host.contains(".") || localSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// 已知国内站、内网和非网页协议不走显式代理，其他公网地址交给代理的规则继续分流。
    static func isOverseas(_ link: String) -> Bool {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", var host = url.host?.lowercased() else { return false }
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !isLocal(host) else { return false }
        return !domesticSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// 非 HTTP 任务不带代理字段，避免影响下载内核共享的 BT 客户端。
    static func engineRequest(for link: String, defaults: UserDefaults = .standard) -> [String: Any]? {
        guard let scheme = URL(string: link)?.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return ProxyRoute.resolve(for: link, defaults: defaults).engineRequest
    }

    static func ytdlpArguments(for link: String) -> [String] {
        ProxyRoute.resolve(for: link).arguments
    }

    static func sessionDictionary(for link: String) -> [AnyHashable: Any] {
        ProxyRoute.resolve(for: link).sessionDictionary
    }

    static func configuration(for url: URL?) -> URLSessionConfiguration {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = sessionDictionary(for: url?.absoluteString ?? "")
        return cfg
    }

    static func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let session = URLSession(configuration: configuration(for: request.url))
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }
}
