import AppKit
import Testing
@testable import IDM

struct MenuBarStatusTests {
    func makeItem(_ status: Item.Status, source: Item.Source = .engine("e1")) -> Item {
        Item(id: UUID().uuidString, source: source, title: "sample", rawTitle: "sample",
             origin: "https://example.com", category: .other, status: status,
             downloaded: 0, total: 100, speed: 0, createdAt: .now, linkKey: "sample")
    }

    @MainActor @Test func menuBarSpeedFormattingAndWidthStayStableAcrossRanges() {
        #expect(MenuBarSpeed.format(0) == "0 KB/s")
        #expect(MenuBarSpeed.format(512) == "0 KB/s")
        #expect(MenuBarSpeed.format(8_400) == "8 KB/s")
        #expect(MenuBarSpeed.format(850_000) == "850 KB/s")
        #expect(MenuBarSpeed.format(12_400_000) == "12.4 MB/s")
        #expect(MenuBarSpeed.format(125_400_000) == "125 MB/s")
        #expect(MenuBarSpeed.format(1_250_000_000) == "1.25 GB/s")

        let idleWidth = MenuBarSpeed.statusImage(speedText: nil).size.width
        let samples = ["0 KB/s", "8 KB/s", "850 KB/s", "1.2 MB/s", "12.4 MB/s", "125 MB/s", "1.25 GB/s"]
        let widths = Set(samples.map { MenuBarSpeed.statusImage(speedText: $0).size.width })
        #expect(widths.count == 1)
        #expect((widths.first ?? 0) > idleWidth)
        #expect(MenuBarSpeed.statusImage(speedText: "12.4 MB/s").isTemplate)
    }

    @MainActor @Test func menuBarSpeedStaysVisibleDuringZeroSpeedDipsAndHidesWhenIdle() {
        #expect(MenuBarSpeed.labelText(for: [], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.failed("err"))], totalSpeed: 123) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.paused), makeItem(.done)], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.failed("err"))], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.running, source: .thunder("t1"))], totalSpeed: 0) == nil)

        #expect(MenuBarSpeed.labelText(for: [makeItem(.running)], totalSpeed: 0) == "0 KB/s")
        #expect(MenuBarSpeed.labelText(for: [makeItem(.resolving(.now))], totalSpeed: 0) == "0 KB/s")
        #expect(MenuBarSpeed.labelText(for: [makeItem(.waiting)], totalSpeed: 0) == "0 KB/s")
        #expect(MenuBarSpeed.labelText(for: [makeItem(.running)], totalSpeed: 12_400_000) == "12.4 MB/s")
    }

    @MainActor @Test func menuBarTaskRowClampsLongTitlesAndProgress() {
        #expect(MenuBarMenu.taskRow(title: "短片.mp4", progress: 0.42) == "短片.mp4  42%")
        let longTitle = "Very.Long.Movie.Title.2026.2160p.WEB-DL.H265.mkv"
        let formatted = MenuBarMenu.taskRow(title: longTitle, progress: 0.875)
        #expect(formatted.hasSuffix("…  87%"))
        #expect(formatted.count <= MenuBarMenu.maxTitleLength + 6)
        #expect(MenuBarMenu.taskRow(title: "line1\n  line2", progress: 1.5) == "line1 line2  100%")
    }

    @Test func currentWorkPrecedesPausedAndFailedRows() {
        let paused = makeItem(.paused)
        let failed = makeItem(.failed("example"))
        let running = makeItem(.running)
        #expect(MenuBarMenu.tasks([paused, failed, makeItem(.done), running]).map(\.id)
            == [running.id, paused.id, failed.id])
        #expect(MenuBarMenu.title(for: paused).hasSuffix(L("已暂停")))
        #expect(MenuBarMenu.title(for: failed).hasSuffix(L("失败")))
        #expect(MenuBarMenu.taskRow(title: "Task", progress: .nan) == "Task")
    }
}
