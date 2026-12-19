import AppKit

extension Item {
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
    var menuStatus: String {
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
    private static let iconHeight: CGFloat = 18
    private static let canvasHeight: CGFloat = 18
    private static let spacing: CGFloat = 5
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    private static let textSlotWidth: CGFloat = {
        let samples = ["999 KB/s", "99.9 MB/s", "999 MB/s", "9.99 GB/s"]
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let widest = samples.map { ($0 as NSString).size(withAttributes: attrs).width }.max() ?? 62
        return ceil(widest) + 2
    }()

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
        if items.contains(where: \.isManagedDownload) { return format(max(0, totalSpeed)) }
        return (items.lazy.compactMap(\.localProcessing).first ?? standalone)?.menuStatus
    }

    static func statusImage(speedText: String?) -> NSImage {
        let icon = BrandGlyph.image(height: iconHeight)
        guard let speedText else { return icon }
        let iconWidth = ceil(icon.size.width)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = (speedText as NSString).size(withAttributes: attrs)
        let slotWidth = max(textSlotWidth, ceil(textSize.width) + 1)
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
        if let processing = item.localProcessing {
            return taskRow(title: item.title, tag: processing.menuStatus)
        }
        if case .failed = item.status { return taskRow(title: item.title, tag: L("失败")) }
        if item.status == .paused { return taskRow(title: item.title, tag: L("已暂停")) }
        return taskRow(title: item.title, progress: item.progress)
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
