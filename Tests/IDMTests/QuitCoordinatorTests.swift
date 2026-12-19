import AppKit
import Testing
@testable import IDM

@MainActor
struct QuitCoordinatorTests {
    private func item(_ status: Item.Status, source: Item.Source = .engine("local")) -> Item {
        Item(id: UUID().uuidString, source: source, title: "Test", rawTitle: "Test", origin: "Test", category: .other,
             status: status, downloaded: 0, total: 100, speed: 0, createdAt: Date(), linkKey: "sample")
    }

    @Test func backgroundLaunchProtectsTasksBeforeAnyWindowAppears() {
        let delegate = AppDelegate()
        let store = delegate.attach(DownloadStore(previewItems: [item(.running)]))
        #expect(delegate.store === store)
        let reply = QuitCoordinator.shouldTerminate(store: delegate.store) { count in
            #expect(count == 1)
            return .alertThirdButtonReturn
        }
        #expect(reply == .terminateCancel)
    }

    @Test func idleQuitsNormallyWithoutAsking() {
        let idle = [item(.done), item(.paused), item(.failed("error")), item(.running, source: .thunder("external"))]
        let store = DownloadStore(previewItems: idle)
        let result = QuitCoordinator.shouldTerminate(store: store) { _ in
            Issue.record("No managed task is running")
            return .alertThirdButtonReturn
        } keepRunning: { Issue.record("Unexpected hide") }
        #expect(result == .terminateNow)
    }

    @Test func activeTasksIncludeLocalWorkButNeverDoubleCountIt() {
        var speech = item(.done)
        speech.file = URL(fileURLWithPath: "/tmp/clip.mp4")
        speech.localProcessing = .init(label: "speech", detail: nil, progress: 0.3, kind: .transcribing)
        var translation = item(.done)
        translation.localProcessing = .init(label: "text", detail: nil, progress: 0.4)
        var export = item(.done)
        export.localProcessing = .init(label: "export", detail: nil, progress: 0.5, kind: .exporting)
        let tasks = [item(.resolving(.now)), item(.running), item(.waiting), speech, speech, translation, export]
        #expect(QuitCoordinator.activeCount(tasks, unlisted: 1) == 7)
        var processing = item(.running)
        processing.localProcessing = speech.localProcessing
        #expect(QuitCoordinator.activeCount([processing]) == 1)
    }

    @Test func onlyExplicitQuitEndsAnActiveDownload() {
        let store = DownloadStore(previewItems: [item(.running), item(.failed("error"))])
        for answer in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn, .alertThirdButtonReturn, .abort] {
            var asked = 0
            var hidden = false
            let result = QuitCoordinator.shouldTerminate(store: store) { count in
                asked = count
                return answer
            } keepRunning: { hidden = true }
            #expect(asked == 1)
            #expect(hidden == (answer == .alertFirstButtonReturn))
            #expect(result == (answer == .alertSecondButtonReturn ? .terminateNow : .terminateCancel))
        }
    }
}
