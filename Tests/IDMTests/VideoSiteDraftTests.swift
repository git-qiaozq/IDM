import Foundation
import Testing
@testable import IDM

struct VideoSiteDraftTests {
    @Test func displaysSavedDomainsIndividuallyAndCanDiscardEdits() {
        let saved = "video.example.org\nmedia.example.net"
        var draft = VideoSiteDraft(saved: saved)
        #expect(draft.rows.map(\.text) == ["video.example.org", "media.example.net"])
        #expect(!draft.differs(from: saved))
        let second = draft.rows[1].id
        draft.update(draft.rows[0].id, with: "https://www.example.com/video?i=1")
        #expect(draft.rows[1].id == second)
        #expect(draft.differs(from: saved))
        #expect(draft.parsed.text == "example.com\nmedia.example.net")
        draft = VideoSiteDraft(saved: saved)
        #expect(draft.parsed.text == saved)
    }

    @Test func addReusesTheEmptyRowAndPastingKeepsNeighboringRows() {
        var draft = VideoSiteDraft(saved: "first.example.org\nlast.example.org")
        let first = draft.rows[0].id
        let last = draft.rows[1].id
        draft.update(first, with: "first.example.org\r\n\r\nhttps://www.video.example.org/watch?id=1")
        #expect(draft.rows.map(\.id).first != first)
        #expect(draft.rows.map(\.id).last == last)
        #expect(draft.parsed.domains == ["first.example.org", "video.example.org", "last.example.org"])
        let firstID = draft.rows[0].id
        draft.update(firstID, with: "")
        #expect(draft.add() == firstID)
        let inserted = draft.appendClipboard("one.example.com\n two.example.com \n")
        #expect(inserted == draft.rows[1].id)
        #expect(draft.parsed.domains == ["one.example.com", "two.example.com", "video.example.org", "last.example.org"])
        let blank = draft.add()
        #expect(blank == draft.add())
        #expect(draft.appendClipboard("\n   \r\n") == nil)
        #expect(draft.rows.count == 5)
    }

    @Test func pasteIntoSingleLineFieldHandlesFlattenedNewlines() {
        var draft = VideoSiteDraft(saved: "example.org")
        let row = draft.add()
        let last = draft.update(row, with: "https://www.one.example.net/watch  two.example.org   three.example.com")
        #expect(draft.rows.count == 4)
        #expect(last == draft.rows[3].id)
        #expect(draft.parsed.text == "example.org\none.example.net\ntwo.example.org\nthree.example.com")
        draft.update(draft.rows[0].id, with: "invalid value")
        #expect(draft.parsed.invalidLines == [1])
        #expect(draft.rows.count == 4)
        let current = draft.rows[1].id
        draft.update(current, with: "example.org example.net")
        #expect(draft.rows.count == 5)
        #expect(draft.rows[1].text == "example.org")
        #expect(draft.rows[2].text == "example.net")
    }

    @Test func validationUsesDisplayedRowNumbersAndNormalizesOnSave() {
        var draft = VideoSiteDraft()
        _ = draft.appendClipboard("https://www.example.org/a#b\nexample.org\nwww.youtube.com\nbad input\nclip.example.net")
        #expect(draft.parsed.invalidLines == [4])
        #expect(draft.parsed.skippedLines == [2, 3])
        let invalid = draft.rows[3].id
        draft.remove(draft.rows[1].id)
        #expect(draft.parsed.invalidLines == [3])
        draft.update(invalid, with: "media.example.org")
        #expect(draft.parsed.invalidLines.isEmpty)
        let saved = draft.parsed.text
        #expect(saved == "example.org\nmedia.example.org\nclip.example.net")
        #expect(VideoSiteDraft(saved: saved).rows.count == 3)
    }

    @Test func removingLastEntryRestoresDefaultHandling() {
        let page = "https://video.example.org/watch"
        var draft = VideoSiteDraft(saved: "example.org")
        #expect(LinkKind.of(page, customDomains: draft.parsed.domains) == .videoSite)
        #expect(LinkKind.of("https://example.org/file.mp4", customDomains: draft.parsed.domains) == .http)
        let row = draft.rows[0].id
        draft.remove(row)
        draft.update(row, with: "example.org")
        #expect(draft.rows.isEmpty)
        #expect(draft.differs(from: "example.org"))
        #expect(draft.parsed.text.isEmpty)
        #expect(LinkKind.of(page, customDomains: draft.parsed.domains) == .http)
    }
}
