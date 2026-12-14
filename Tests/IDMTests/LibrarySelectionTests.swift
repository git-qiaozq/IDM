import AppKit
import Testing
@testable import IDM

@MainActor
struct LibrarySelectionTests {
    private func row(_ id: String, _ category: IDM.Category, _ status: Item.Status = .done) -> Item {
        Item(id: id, source: .engine(id), title: id, rawTitle: id, origin: "example.org",
             category: category, status: status, downloaded: 0, total: 0, speed: 0,
             file: nil, createdAt: Date(), thumbRemote: nil, linkKey: id)
    }

    @Test func completedPageTogglesIndividualItemsWithoutModifiers() {
        let store = DownloadStore(previewItems: [
            row("a", .movie), row("b", .video), row("c", .cloud), row("d", .other, .running)
        ])
        store.section = .done
        store.beginLibrarySelection()
        let rows = store.visibleItems
        #expect(rows.map(\.id) == ["a", "b", "c"])
        for id in ["b", "a", "b", "c"] {
            store.selectItem(id, in: rows, command: false, shift: false)
        }
        #expect(store.selectedVisibleItems.map(\.id) == ["a", "c"])
        store.selectAllVisibleTasks(toggle: true)
        #expect(store.selectedIDs == ["a", "b", "c"])
        store.selectAllVisibleTasks(toggle: true)
        #expect(store.selectedIDs.isEmpty && store.isSelectingTasks)
        store.selectAllVisibleTasks()
        store.selectAllVisibleTasks()
        #expect(store.selectedVisibleItems.map(\.id) == rows.map(\.id))
        store.endLibrarySelection()
        #expect(!store.isSelectingTasks && store.selectedID == nil && store.selectedIDs.isEmpty)
    }

    @Test(arguments: IDM.Category.allCases)
    func categorySelectAllStaysWithinSearchAndSection(_ category: IDM.Category) {
        let other: IDM.Category = category == .video ? .movie : .video
        let store = DownloadStore(previewItems: [
            row("match 1", category), row("hidden", category), row("match 2", category, .running),
            row("match 3", other), row("match 4", other, .paused)
        ])
        store.section = .category(category)
        store.selectAllVisibleTasks()
        #expect(store.selectedVisibleItems.map(\.id) == ["match 2", "match 1", "hidden"])
        store.search = "MATCH"
        #expect(store.selectedIDs.isEmpty && store.isSelectingTasks)
        store.selectAllVisibleTasks()
        #expect(store.selectedVisibleItems.map(\.id) == ["match 2", "match 1"])
        store.search = "not present"
        store.selectAllVisibleTasks()
        #expect(store.selectedVisibleItems.isEmpty && store.selectedIDs.isEmpty)
        store.search = ""
        store.selectAllVisibleTasks()
        store.section = .category(other)
        #expect(!store.isSelectingTasks && store.selectedIDs.isEmpty)
        store.selectAllVisibleTasks()
        #expect(store.selectedIDs == ["match 3", "match 4"])
        store.section = .done
        #expect(store.selectedVisibleItems.isEmpty && !store.isSelectingTasks)
    }

    @Test func keyboardAndRangeSelectionRespectTheCurrentOrder() {
        let store = DownloadStore(previewItems: [row("a", .video), row("b", .video), row("c", .video, .running)])
        store.section = .category(.video)
        store.beginLibrarySelection()
        store.selectItem("c", in: store.visibleItems, command: false, shift: false)
        store.selectItem("b", in: store.visibleItems, command: false, shift: true)
        #expect(store.selectedVisibleItems.map(\.id) == ["c", "a", "b"])
        #expect(store.handleKey(.space))
        #expect(store.selectedIDs == ["c", "a"])
        #expect(MainTaskKey.nativeCommand(keyCode: 0, flags: .command) == .selectAll)
        #expect(MainTaskKey.nativeCommand(keyCode: 0, flags: [.command, .option]) == nil)
        #expect(MainTaskKey.nativeCommand(keyCode: 53, flags: []) == .cancel)
        #expect(MainTaskKey.nativeCommand(keyCode: 53, flags: .command) == nil)
    }

    @Test func activeAndTrashPagesKeepTheirOwnControls() {
        let store = DownloadStore(previewItems: [row("a", .movie, .paused)])
        for pane in [Pane.active, .trash] {
            store.section = pane
            store.beginLibrarySelection()
            store.selectAllVisibleTasks()
            #expect(!store.isSelectingTasks && store.selectedIDs.isEmpty)
        }
    }
}
