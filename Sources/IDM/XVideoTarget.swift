import Foundation

/// 原帖中的媒体序号和视频卡片是 X 的两种不同表示。任务和去重始终使用原来的选中链接。
struct XVideoTarget {
    let post: String
    let id: String
    let index: String

    init?(_ raw: String) {
        guard let match = raw.wholeMatch(of: #/(https://x\.com/[A-Za-z0-9_]{1,15}/status/([1-9][0-9]{0,19}))/video/([1-9][0-9]{0,2})/#) else { return nil }
        post = String(match.1)
        id = String(match.2)
        index = String(match.3)
    }

    func missingIndex(_ error: String?) -> Bool {
        error == "[twitter] \(id): Video #\(index) is unavailable"
    }

    // 卡片的整帖解析只接受同帖、单条、由 X 自己托管的视频。拒绝外链、合集和多条结果。
    func acceptsCard(_ data: Data) -> Bool {
        guard index == "1", let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (info["_type"] as? String ?? "video") == "video", info["entries"] == nil,
              info["display_id"] as? String == id,
              (info["extractor_key"] as? String)?.lowercased() == "twitter",
              let formats = info["formats"] as? [[String: Any]], !formats.isEmpty else { return false }
        func trusted(_ format: [String: Any]) -> Bool {
            guard let raw = format["url"] as? String, let url = URLComponents(string: raw) else { return false }
            return raw.hasPrefix("https://video.twimg.com/") && url.host == "video.twimg.com" && url.port == nil
                && url.user == nil && url.password == nil && format["has_drm"] as? Bool != true
        }
        return formats.allSatisfy(trusted)
            && (info["url"] == nil || trusted(info))
            && (info["requested_formats"] as? [[String: Any]] ?? []).allSatisfy(trusted)
    }

    /// 仅在本次任务中使用，不写入视频历史。只允许完整 MP4 和顶层播放清单。
    struct Playback: Sendable {
        let url: String

        init?(_ raw: String) {
            guard raw.utf8.count <= 8192, raw.hasPrefix("https://video.twimg.com/"),
                  !raw.contains(where: { $0.isWhitespace || $0 == "\\" || $0.isNewline }),
                  let parts = URLComponents(string: raw), parts.host == "video.twimg.com",
                  parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
                  parts.percentEncodedPath.wholeMatch(of: #//(?:ext_tw_video|amplify_video)/[0-9]{1,24}/(?:pu/)?(?:pl/[a-zA-Z0-9_.-]+\.m3u8|vid/(?:avc1/)?[0-9]+x[0-9]+/[a-zA-Z0-9_.-]+\.mp4)/#) != nil,
                  !(parts.queryItems ?? []).contains(where: { ["range", "start", "end"].contains($0.name.lowercased()) })
            else { return nil }
            url = raw
        }
    }
}
