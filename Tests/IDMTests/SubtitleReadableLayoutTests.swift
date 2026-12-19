import Foundation
import Testing
@testable import IDM

struct SubtitleReadableLayoutTests {
    typealias Cue = SubtitlePolisher.Cue
    let previous = "our goal is to bring this service"
    let source = "to every American by the summer of 2027's travel season."
    let old = "到 2027 年夏季旅行季时 将这项服务带给每一位美国人"
    let short = "2027 年暑期出游季前 惠及全美民众"

    @Test func shortensTheActualDeadlineWithoutDroppingYearOrUniversalScope() {
        let cues: [Cue] = [
            .init(startMs: 49680, endMs: 51800, text: "我们的目标是让这项服务", secondaryText: previous),
            .init(startMs: 51840, endMs: 56480, text: old, secondaryText: source)
        ]
        let next = SubtitleMeaningLayout.apply(sources: [previous, source], to: cues)
        #expect(next[1].text == short)
        #expect(next[1].startMs == 51840 && next[1].endMs == 56480)
        #expect(next[1].secondaryText == source)
        let ass = SubtitlePolisher.renderASS(next, bilingual: true, allowCombinedText: false)
        let line = ass.components(separatedBy: "\n").first { $0.contains(short) } ?? ""
        #expect(line.components(separatedBy: #"\N"#).count == 2)
        #expect(!ass.contains(#"\fscx"#))
        #expect(SubtitleMeaningLayout.apply(sources: ["Another sentence", source], to: cues)[1].text == old)
    }

    @Test func unknownLongLinesWrapAtOriginalSizeAndPreserveEveryChineseCharacter() {
        let text = "我们会把这个需要看很多次才能读完的句子原样显示给所有读者而不是把原本清楚的字形压成又瘦又窄的形状"
        let cue = Cue(startMs: 300, endMs: 5300, text: text, secondaryText: "Long text keeps its original type size.")
        let ass = SubtitlePolisher.renderASS([cue], bilingual: true, allowCombinedText: false)
        let row = ass.components(separatedBy: "\n").first { $0.hasPrefix("Dialogue:") } ?? ""
        #expect(ass.contains("Style: Default,PingFang SC,70,"))
        #expect(!row.contains(#"\fscx"#))
        let ch = row.components(separatedBy: #"\N{\rSecondary}"#).first ?? ""
        let lastColumn = ch.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).last
        #expect(lastColumn?.replacingOccurrences(of: #"\N"#, with: "") == text)
        #expect(ch.contains(#"\N"#))
        #expect(row.contains("0:00:00.30,0:00:05.30"))
        let narrow = SubtitlePolisher.renderASS([cue], bilingual: true, allowCombinedText: false, presentationWidth: 600)
        #expect(narrow.contains("Style: Default,PingFang SC,40,"))
        #expect(!narrow.contains(#"\fscx"#))
    }

    @Test func oldLineWrapDoesNotMoveTheLastChineseCharacterIntoTheOriginal() throws {
        let input = #"""
        Dialogue: 0,0:00:49.68,0:00:51.80,Default,,0,0,0,,我们的目标是让这项服务\N{\rSecondary}our goal is to bring this service
        Dialogue: 0,0:00:51.84,0:00:56.48,Default,,0,0,0,,{\an8}到 2027 年夏季旅行季时 将这项服务带给每一位美国\N人\N{\rSecondary}to every American by the summer\Nof 2027's travel season.
        """#
        let cues = SubtitlePolisher.parseASSCues(input)
        try #require(cues.count == 2)
        #expect(cues[1] == Cue(startMs: 51840, endMs: 56480, text: old, secondaryText: source, alignment: 8))
        let reviewed = SubtitleMeaningLayout.apply(sources: cues.map { $0.secondaryText ?? $0.text }, to: cues)
        #expect(reviewed[1].text == short)
        #expect(reviewed[1].secondaryText == source)
        let chinese = SubtitlePolisher.parseChineseSubtitleTrack(input, fileExtension: "ass")
        #expect(chinese.map(\.text) == ["我们的目标是让这项服务", old])
        #expect(chinese.allSatisfy { $0.secondaryText == nil })
        let editing = try #require(SubtitlePolisher.editingSRT(from: input))
        #expect(editing.contains("00:00:51,840 --> 00:00:56,480\n\(old)\n\(source)\n"))
        #expect(!editing.contains("an8"))
    }

    @Test func longLinesKeepBothLanguagesAndAvoidAnOrphanCharacter() throws {
        let cue = Cue(startMs: 51840, endMs: 56480, text: old, secondaryText: source)
        let ass = SubtitlePolisher.renderASS([cue], bilingual: true, allowCombinedText: false)
        let shown = try #require(SubtitlePolisher.parseASSPlainText(ass).first)
        let lines = shown.text.split(separator: "\n")
        try #require(lines.count == 3)
        #expect(lines[0].count > 3 && lines[1].count > 3)
        #expect(SubtitlePolisher.parseASSCues(ass) == [cue])
        #expect(SubtitleASSAudit.reviewTimes(in: ass, expected: [cue]).isEmpty)
    }

    @Test(arguments: [600, 1080, 1920])
    func wrapsAtTheChinesePhraseBoundaryWhenBothPhrasesFit(_ width: Int) throws {
        let cue = Cue(startMs: 0, endMs: 4000, text: old, secondaryText: source)
        let ass = SubtitlePolisher.renderASS([cue], bilingual: true, allowCombinedText: false, presentationWidth: width)
        let shown = try #require(SubtitlePolisher.parseASSPlainText(ass).first)
        let lines = shown.text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(Array(lines.prefix(2)) == ["到 2027 年夏季旅行季时", "将这项服务带给每一位美国人"])
    }

    @Test func translatingWrappedASSUsesOnlyTheOriginalAndKeepsTheInputFile() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let input = dir.appendingPathComponent("Clip.en.ass")
        let original = #"Dialogue: 0,0:00:01.20,0:00:04.80,Default,,0,0,0,,{\an8}原来这段译文会换\N行\N{\rSecondary}We can test the timing\Nof this subtitle."#
        try Data(original.utf8).write(to: input)
        let english = "We can test the timing of this subtitle."
        var config = SubtitlePolishConfig()
        config.bilingual = true
        let result = await SubtitlePolisher.process(videoURL: dir.appendingPathComponent("Clip.mp4"),
            config: config, mode: .translate, movieSubtitleLookup: MovieSubtitleLookup(fetch: { _, _ in nil }),
            aiTranslator: { batch, isChinese, bilingual in
                #expect(!isChinese && bilingual)
                #expect(batch == [english])
                return (["我们可以测试这句字幕的时间\n" + english], true)
            })
        #expect(result?.status == .success)
        let output = try #require(result?.outputURL)
        let cues = SubtitlePolisher.parseASSCues(try String(contentsOf: output, encoding: .utf8))
        #expect(cues == [Cue(startMs: 1200, endMs: 4800, text: "我们可以测试这句字幕的时间", secondaryText: english, alignment: 8)])
        #expect(try String(contentsOf: input, encoding: .utf8) == original)
    }

    @Test(arguments: [360, 600, 1080, 1920])
    func bothLanguagesRoundTripWithMixedPunctuationAndLongTokens(_ width: Int) {
        let cues = [
            Cue(startMs: 0, endMs: 50, text: old, secondaryText: source, alignment: 8),
            Cue(startMs: 100, endMs: 4000, text: "欢迎访问 www.example.org/language/english/subtitles 了解更多详情",
                secondaryText: "See https://example.org/this/long/part/which/must/not/change for the remaining details."),
            Cue(startMs: 5000, endMs: 7900, text: "更新到 Swift 6.4.4 后可以在 Mac 上打开 PDF，再导出 SRT。",
                secondaryText: "A long sentence, with commas and spaces, should remain intact across line breaks."),
            Cue(startMs: 8000, endMs: 10400, text: "长编号", secondaryText: String(repeating: "0123456789ABC", count: 8))
        ]
        let ass = SubtitlePolisher.renderASS(cues, bilingual: true, allowCombinedText: false, presentationWidth: width)
        #expect(SubtitlePolisher.parseASSCues(ass) == cues)
        #expect(ass.components(separatedBy: #"\N{\rSecondary}"#).count == cues.count + 1)
        #expect(!ass.contains(#"\fscx"#))
    }

    @Test func unmarkedLineBreaksDoNotImplyAnotherLanguage() {
        let ass = #"""
        Dialogue: 0,0:00:01.20,0:00:02.80,Default,,0,0,0,,- Where?\N- Here.
        Dialogue: 0,0:00:03.20,0:00:04.80,Default,,0,0,0,,单语字幕\N继续显示
        """#
        let cues = SubtitlePolisher.parseASSCues(ass)
        #expect(cues.allSatisfy { $0.secondaryText == nil })
        #expect(cues.map(\.text) == ["- Where?\n- Here.", "单语字幕\n继续显示"])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SHANDIAN_READABLE_QA_DIR"] != nil))
    func rendersReviewCopyOfExactDownloadedSubtitle() throws {
        let output = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SHANDIAN_READABLE_QA_DIR"]))
        let home = FileManager.default.homeDirectoryForCurrentUser
        let input = home.appendingPathComponent("Downloads/符合条件的美国人可在线首次申领护照 - Secretary Marco Rubio.zh-en.ass")
        let before = try Data(contentsOf: input)
        let cues = SubtitlePolisher.parseASSCues(String(decoding: before, as: UTF8.self))
        let reviewed = SubtitleMeaningLayout.apply(sources: cues.map { $0.secondaryText ?? $0.text }, to: cues)
        let target = try #require(reviewed.first { $0.startMs == 51840 })
        #expect(target.text == short)
        #expect(target.endMs == 56480)
        let result = SubtitlePolisher.renderASS(reviewed, bilingual: true, allowCombinedText: false)
        #expect(!result.contains(#"\fscx"#))
        #expect(try Data(contentsOf: input) == before)
        try Data(result.utf8).write(to: output.appendingPathComponent("Rubio-原字号复核.ass"), options: .atomic)
    }
}
