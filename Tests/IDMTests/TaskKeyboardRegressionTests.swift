import AppKit
import SwiftUI
import Testing
@testable import IDM

struct TaskKeyboardRegressionTests {
    @Test func removeRequiresExactCommandDeleteNotAnEditingKey() {
        #expect(MainTaskKey.resolve(.delete, modifiers: .command) == .remove)
        #expect(MainTaskKey.resolve(.delete, modifiers: []) == nil)
        #expect(MainTaskKey.resolve(.deleteForward, modifiers: .command) == nil)
        #expect(MainTaskKey.resolve(.delete, modifiers: [.command, .option]) == nil)
    }

    @Test func nativeRemovalMatchesCommandBackspaceOnly() {
        #expect(MainTaskKey.nativeCommand(keyCode: 51, flags: [.command]) == .remove)
        #expect(MainTaskKey.nativeCommand(keyCode: 51, flags: [.command, .capsLock]) == .remove)
        #expect(MainTaskKey.nativeCommand(keyCode: 51, flags: []) == nil)
        #expect(MainTaskKey.nativeCommand(keyCode: 51, flags: [.command, .shift]) == nil)
        #expect(MainTaskKey.nativeCommand(keyCode: 117, flags: [.command]) == nil)
        #expect(MainTaskKey.nativeCommand(keyCode: 125, flags: [.numericPad, .function]) == .next)
    }

    @Test func navigationDoesNotStealModifiedKeysOrTab() {
        #expect(MainTaskKey.resolve(.tab, modifiers: []) == nil)
        #expect(MainTaskKey.resolve(.leftArrow, modifiers: []) == .sidebar)
        #expect(MainTaskKey.resolve(.leftArrow, modifiers: .option) == nil)
        #expect(MainTaskKey.resolve(.upArrow, modifiers: .shift) == nil)
        #expect(MainTaskKey.resolve(.downArrow, modifiers: []) == .next)
        #expect(MainTaskKey.resolve(.escape, modifiers: []) == .cancel)
    }

    @Test func selectionStartsAtCorrectEndAndNeverWraps() {
        let ids = ["a", "b", "c"]
        #expect(MainTaskKey.adjacent(in: ids, selected: nil, forward: true) == "a")
        #expect(MainTaskKey.adjacent(in: ids, selected: "filtered", forward: false) == "c")
        #expect(MainTaskKey.adjacent(in: ids, selected: "a", forward: false) == "a")
        #expect(MainTaskKey.adjacent(in: ids, selected: "b", forward: true) == "c")
        #expect(MainTaskKey.adjacent(in: ids, selected: "b", forward: false) == "a")
        #expect(MainTaskKey.adjacent(in: ids, selected: "c", forward: true) == "c")
        #expect(MainTaskKey.adjacent(in: [], selected: "c", forward: true) == nil)
    }

    @MainActor @Test func shiftSelectionCanShrinkBackThroughItsAnchor() {
        let store = DownloadStore(startServices: false)
        let rows = ["a", "b", "c", "d"].map {
            Item(id: $0, source: .engine($0), title: $0, rawTitle: $0, origin: "example.org",
                 category: .other, status: .waiting, downloaded: 0, total: 0, speed: 0,
                 file: nil, createdAt: Date(), thumbRemote: nil, linkKey: $0)
        }
        store.selectItem("b", in: rows, command: false, shift: false)
        store.selectItem("d", in: rows, command: false, shift: true)
        #expect(store.selectedIDs == ["b", "c", "d"])
        store.selectItem("c", in: rows, command: false, shift: true)
        #expect(store.selectedIDs == ["b", "c"])
        store.selectItem("a", in: rows, command: false, shift: true)
        #expect(store.selectedIDs == ["a", "b"] && store.selectedID == "a")
        #expect(MainTaskKey.nativeCommand(keyCode: 126, flags: [.shift, .function]) == .previous)
    }
}
