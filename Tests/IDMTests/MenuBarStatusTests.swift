import AppKit
import Testing
@testable import IDM

struct MenuBarStatusTests {
    func makeItem(_ status: Item.Status, source: Item.Source = .engine("e1")) -> Item {
        Item(id: UUID().uuidString, source: source, title: "sample", rawTitle: "sample",
             origin: "https://example.com", category: .other, status: status,
             downloaded: 0, total: 100, speed: 0, createdAt: .now, linkKey: "sample")
    }

    @MainActor @Test func menuBarTextUsesOnlyTheWidthOfItsCurrentRange() {
        #expect(MenuBarSpeed.format(0) == "0 KB/s")
        #expect(MenuBarSpeed.format(512) == "0 KB/s")
        #expect(MenuBarSpeed.format(8_400) == "8 KB/s")
        #expect(MenuBarSpeed.format(850_000) == "850 KB/s")
        #expect(MenuBarSpeed.format(12_400_000) == "12.4 MB/s")
        #expect(MenuBarSpeed.format(125_400_000) == "125 MB/s")
        #expect(MenuBarSpeed.format(1_250_000_000) == "1.25 GB/s")

        let idleWidth = MenuBarSpeed.statusImage(speedText: nil).size.width
        let sameRangeSpeed = ["11.1 MB/s", "12.4 MB/s", "88.9 MB/s"]
        #expect(Set(sameRangeSpeed.map { MenuBarSpeed.statusImage(speedText: $0).size.width }).count == 1)
        for prefix in ["转写", "Translating"] {
            let labels = ["12%", "45%", "99%"].map { prefix + " " + $0 }
            #expect(Set(labels.map { MenuBarSpeed.statusImage(speedText: $0).size.width }).count == 1)
        }
        let shortWidth = MenuBarSpeed.statusImage(speedText: "0 KB/s").size.width
        let wideWidth = MenuBarSpeed.statusImage(speedText: "12.4 MB/s").size.width
        #expect(shortWidth > idleWidth && shortWidth < wideWidth)
        let image = MenuBarSpeed.statusImage(speedText: "12.4 MB/s")
        #expect(image.isTemplate)
        #expect(image === MenuBarSpeed.statusImage(speedText: "12.4 MB/s"))
        #expect(MenuBarSpeed.statusImage(speedText: nil).isTemplate)
    }

    @MainActor @Test func menuBarSpeedStaysVisibleDuringZeroSpeedDipsAndHidesWhenIdle() {
        #expect(MenuBarSpeed.labelText(for: [], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.failed("err"))], totalSpeed: 123) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.paused), makeItem(.done)], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.failed("err"))], totalSpeed: 0) == nil)
        #expect(MenuBarSpeed.labelText(for: [makeItem(.running, source: .thunder("t1"))], totalSpeed: 0) == nil)

        #expect(MenuBarSpeed.labelText(for: [makeItem(.running)], totalSpeed: 0) == L("解析中"))
        #expect(MenuBarSpeed.labelText(for: [makeItem(.resolving(.now))], totalSpeed: 0) == L("解析中"))
        #expect(MenuBarSpeed.labelText(for: [makeItem(.waiting)], totalSpeed: 0) == L("等待中"))
        var slow = makeItem(.running)
        slow.downloaded = 20
        #expect(MenuBarSpeed.labelText(for: [slow], totalSpeed: 0) == "0 KB/s")
        slow.videoStage = .preparing
        #expect(MenuBarSpeed.labelText(for: [slow], totalSpeed: 0) == L("解析中"))
        #expect(MenuBarSpeed.labelText(for: [makeItem(.running)], totalSpeed: 12_400_000) == "12.4 MB/s")
    }

    @MainActor @Test func stageIsVisibleInTheMenuAndAlongsideTheIcon() {
        var item = makeItem(.running)
        item.downloaded = 37
        for (stage, text) in [(VideoJob.Stage.merging, L("合并中")), (.converting, L("转换中")),
                              (.transcribing, L("转写") + " 37%"), (.translating, L("翻译") + " 37%")] {
            item.videoStage = stage
            #expect(MenuBarSpeed.labelText(for: [item], totalSpeed: 0) == text)
            #expect(MenuBarMenu.title(for: item) == "sample  " + text)
            #expect(MenuBarSpeed.labelText(for: [item, makeItem(.running)], totalSpeed: 8500) == "9 KB/s")
        }
        #expect(MenuBarMenu.title(for: makeItem(.waiting)).hasSuffix(L("等待中")))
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

    @MainActor @Test func processingRowsUseTheirOwnProgressAndYieldToTransfers() {
        var item = makeItem(.done)
        let transcription = Item.LocalProcessing(label: "speech", detail: nil, progress: 0.42, kind: .transcribing)
        item.localProcessing = transcription
        #expect(MenuBarMenu.tasks([item]).map(\.id) == [item.id])
        #expect(MenuBarMenu.title(for: item) == "sample  " + L("转写") + " 42%")
        #expect(MenuBarSpeed.labelText(for: [item], totalSpeed: 0) == L("转写") + " 42%")
        #expect(MenuBarSpeed.labelText(for: [], totalSpeed: 0, standalone: transcription) == L("转写") + " 42%")
        item.localProcessing = .init(label: "translations", detail: nil, progress: 1)
        #expect(MenuBarSpeed.labelText(for: [item], totalSpeed: 0) == L("翻译") + " 99%")
        #expect(MenuBarSpeed.labelText(for: [item, makeItem(.running)], totalSpeed: 8_000) == "8 KB/s")
        item.localProcessing = .init(label: "video", detail: nil, progress: 0.25, kind: .exporting)
        #expect(MenuBarSpeed.labelText(for: [item], totalSpeed: 0) == L("导出") + " 25%")
    }

    @Test func onlyNewSuccessfulTranslationsOutsideBatchesNotify() {
        let before = VideoJob(url: "https://example.com/video", title: "demo", site: "video",
                              filePath: "/tmp/demo.mp4", state: .done, subtitleProcessing: true)
        var after = before
        after.subtitleProcessing = nil
        after.subtitleResultStatus = .success
        after.subtitleDidTranslate = true
        #expect(DownloadStore.translatedVideoForNotification(after, after: before, inBatch: false)?.path == after.filePath)
        #expect(DownloadStore.translatedVideoForNotification(after, after: before, inBatch: true) == nil)
        #expect(DownloadStore.translatedVideoForNotification(after, after: after, inBatch: false) == nil)
        after.subtitleResultStatus = .warning
        #expect(DownloadStore.translatedVideoForNotification(after, after: before, inBatch: false) == nil)
        after.subtitleResultStatus = .success
        after.subtitleDidTranslate = false
        #expect(DownloadStore.translatedVideoForNotification(after, after: before, inBatch: false) == nil)
    }
}
