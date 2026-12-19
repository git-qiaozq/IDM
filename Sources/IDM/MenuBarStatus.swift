import AppKit

extension Item {
    var subtitleStage: String? {
        if let localProcessing { return localProcessing.menuStatus }
        guard status == .running, videoStage == .transcribing || videoStage == .translating else { return nil }
        let kind: LocalProcessing.Kind = videoStage == .transcribing ? .transcribing : .translating
        return LocalProcessing.menuStatus(for: kind, progress: progress)
    }

    /// 下载列表还包含暂停和失败的记录。它们以及外部迅雷任务都不会占用 IDM 的传输进度。
    var isManagedDownload: Bool {
        if case .thunder = source { return false }
        return switch status {
        case .running, .resolving, .waiting: true
        case .paused, .failed, .done: false
        }
    }
}

extension Item.LocalProcessing {
    var menuStatus: String { Self.menuStatus(for: kind, progress: progress) }

    static func menuStatus(for kind: Kind, progress: Double) -> String {
        let stage = switch kind {
        case .transcribing: L("转写")
        case .translating: L("翻译")
        case .exporting: L("导出")
        }
        guard progress.isFinite, progress > 0 else { return stage }
        return "\(stage) \(Int(min(0.99, max(0.01, progress)) * 100))%"
    }
}

@MainActor
enum MenuBarSpeed {
    private static let canvasHeight: CGFloat = 18
    private static let spacing: CGFloat = 3
    private static let icon = BrandGlyph.image(height: canvasHeight)
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static var lastImage: (text: String, image: NSImage)?

    static func format(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond >= 1000 else { return "0 KB/s" }
        let kb = Double(bytesPerSecond) / 1000.0
        if kb < 999.5 {
            return "\(Int(kb.rounded())) KB/s"
        }
        let mb = kb / 1000.0
        if mb < 100 {
            return String(format: "%.1f MB/s", mb)
        }
        if mb < 999.5 {
            return "\(Int(mb.rounded())) MB/s"
        }
        let gb = mb / 1000.0
        if gb < 10 {
            return String(format: "%.2f GB/s", gb)
        }
        if gb < 100 {
            return String(format: "%.1f GB/s", gb)
        }
        return "\(Int(gb.rounded())) GB/s"
    }

    static func labelText(for items: [Item], totalSpeed: Int64, standalone: Item.LocalProcessing? = nil) -> String? {
        let active = items.filter(\.isManagedDownload)
        if totalSpeed > 0, active.contains(where: { $0.status == .running && $0.videoStage?.isPostProcessing != true }) {
            return format(totalSpeed)
        }
        if active.contains(where: { $0.videoStage == .merging }) { return L("合并中") }
        if active.contains(where: { $0.videoStage == .converting }) { return L("转换中") }
        if let operation = active.compactMap(\.subtitleStage).first { return operation }
        if active.contains(where: { $0.status == .running && $0.downloaded > 0 && $0.videoStage != .preparing }) {
            return format(0)
        }
        if active.contains(where: { $0.status != .waiting }) { return L("解析中") }
        if let processing = items.lazy.compactMap(\.localProcessing).first ?? standalone { return processing.menuStatus }
        return active.isEmpty ? nil : L("等待中")
    }

    static func statusImage(speedText: String?) -> NSImage {
        guard let speedText else { return icon }
        if let lastImage, lastImage.text == speedText { return lastImage.image }
        let iconWidth = ceil(icon.size.width)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = (speedText as NSString).size(withAttributes: attrs)
        let slotWidth = ceil(textSize.width) + 1
        let totalWidth = iconWidth + spacing + slotWidth
        let image = NSImage(size: NSSize(width: totalWidth, height: canvasHeight), flipped: false) { _ in
            icon.draw(in: NSRect(x: 0, y: (canvasHeight - icon.size.height) / 2,
                                 width: icon.size.width, height: icon.size.height))
            let textRect = NSRect(
                x: iconWidth + spacing,
                y: floor((canvasHeight - textSize.height) / 2),
                width: slotWidth,
                height: ceil(textSize.height)
            )
            (speedText as NSString).draw(in: textRect, withAttributes: attrs)
            return true
        }
        image.isTemplate = true
        lastImage = (speedText, image)
        return image
    }
}

enum MenuBarMenu {
    static let maxTitleLength = 22

    static func tasks(_ items: [Item]) -> [Item] {
        var live = [Item](), idle = [Item]()
        for item in items {
            switch item.status {
            case .paused, .failed: idle.append(item)
            case .done:
                if item.localProcessing != nil { live.append(item) }
            default: live.append(item)
            }
        }
        return live + idle
    }

    static func title(for item: Item) -> String {
        if let stage = item.subtitleStage { return taskRow(title: item.title, tag: stage) }
        let tag: String
        switch item.status {
        case .failed: tag = L("失败")
        case .paused: tag = L("已暂停")
        case .waiting: tag = L("等待中")
        case .resolving: tag = L("解析中")
        case .running where item.videoStage == .preparing: tag = L("解析中")
        case .running where item.videoStage == .merging: tag = L("合并中")
        case .running where item.videoStage == .converting: tag = L("转换中")
        case .running where item.isLive: tag = L("正在录制直播")
        case .running where item.total == 0 && item.progress == 0:
            tag = item.downloaded > 0 || item.avgSpeed > 0 ? L("正在下载") : L("解析中")
        default: return taskRow(title: item.title, progress: item.progress)
        }
        return taskRow(title: item.title, tag: tag)
    }

    static func taskRow(title: String, tag: String? = nil, progress: Double? = nil) -> String {
        let clean = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let short = clean.count > maxTitleLength ? String(clean.prefix(maxTitleLength - 1)) + "…" : clean
        var parts = [String]()
        if let tag { parts.append(tag) }
        if let progress, progress.isFinite {
            parts.append("\(Int(min(1, max(0, progress)) * 100))%")
        }
        return parts.isEmpty ? short : short + "  " + parts.joined(separator: " ")
    }
}
