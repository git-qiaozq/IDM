import Foundation
import Testing
@testable import IDM

struct SubtitleDeduplicationTests {
    typealias Engine = SubtitlePolisher
    typealias Cue = Engine.Cue

    @Test func keepsParallelDialogueDistinctPositionsAndLaterRepeatsInSourceOrder() {
        let original = Cue(startMs: 200, endMs: 1000, text: "Are you ready?")
        let other = Cue(startMs: 200, endMs: 1000, text: "Yes.")
        let sign = Cue(startMs: 200, endMs: 1000, text: original.text, alignment: 8)
        let differentEnd = Cue(startMs: 200, endMs: 1001, text: original.text)
        let bilingual = Cue(startMs: 200, endMs: 1000, text: original.text, secondaryText: "准备好了吗？")
        let repeatLater = Cue(startMs: 2000, endMs: 2800, text: original.text)
        let input = [original, other, original, sign, differentEnd, sign, bilingual, repeatLater, original]
        let expected = [original, other, sign, differentEnd, bilingual, repeatLater]
        for rolling in [true, false] {
            #expect(Engine.prepareTranslationCues(input, resolveRollingOverlap: rolling) == expected)
        }
    }

    @Test func comparesOriginalTimesBeforeOverlapClipping() {
        let a = Cue(startMs: 0, endMs: 2600, text: "Keep both.")
        let b = Cue(startMs: 0, endMs: 2400, text: "Keep both.")
        let c = Cue(startMs: 2200, endMs: 2900, text: "Continue.")
        let result = Engine.prepareTranslationCues([a, a, b, b, c], resolveRollingOverlap: true)
        #expect(result.map(\.endMs) == [2200, 2200, 2900])
    }

    @Test func preservesDifferentWebVTTPositionsAndSpeakers() {
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:02.000 line:12%
        <v Alice>Hello!

        00:00:01.000 --> 00:00:02.000 line:95%
        <v Alice>Hello!

        00:00:01.000 --> 00:00:02.000 line:95%
        <v Bob>Hello!

        00:00:01.000 --> 00:00:02.000 line:12%
        <v Alice>Hello!
        """
        let result = Engine.prepareTranslationCues(Engine.parse(vtt), resolveRollingOverlap: true)
        #expect(result.map(\.text) == ["Hello!", "Hello!", "Hello!"])
    }

    @Test func rollingCleanupKeepsParallelSpeakersAndLaterRepetitions() {
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:02.000
        <v Alice><00:00:01.100>Hello!

        00:00:01.000 --> 00:00:02.000
        <v Bob><00:00:01.100>Hello!

        00:00:01.000 --> 00:00:02.000
        <v Alice><00:00:01.100>Hello!

        00:00:12.000 --> 00:00:13.000
        <v Bob><00:00:12.100>Hello!
        """
        let prepared = Engine.prepareTranslationCues(Engine.parse(vtt), resolveRollingOverlap: true)
        let clean = Engine.cleanRollingSubtitles(prepared, mergeFragments: false)
        #expect(clean.map(\.startMs) == [1000, 1000, 12000])
    }

    @Test func sameWordsInDifferentASSPositionsAndVoicesRemainSeparate() {
        let body = #"""
        Dialogue: 0,0:00:01.00,0:00:02.00,Default,Alice,0,0,0,,{\pos(100,50)}你好
        Dialogue: 1,0:00:01.00,0:00:02.00,Default,Alice,0,0,0,,{\pos(100,50)\bord2}你好
        Dialogue: 0,0:00:01.00,0:00:02.00,Default,Alice,0,0,0,,{\pos(500,80)}你好
        Dialogue: 0,0:00:01.00,0:00:02.00,Default,Bob,0,0,0,,{\pos(100,50)}你好
        """#
        let parsed = Engine.parseChineseSubtitleTrack(body, fileExtension: "ass")
        let prepared = Engine.prepareTranslationCues(parsed, resolveRollingOverlap: false)
        #expect(prepared.map(\.text) == ["你好", "你好", "你好"])
    }

    private actor Requests {
        var received = [String]()
        func translate(_ lines: [String]) -> [String] {
            lines.map { text in
                received.append(text)
                return "译句\(received.count)\n" + text
            }
        }
    }

    @Test(arguments: ["srt", "vtt", "ass"])
    func repeatedLayersAreRemovedBeforeTranslationAndOnRetranslation(_ ext: String) async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let video = dir.appendingPathComponent("Sample.mp4")
        let source = dir.appendingPathComponent("Sample.en." + ext)
        let entries = ["We should go now.", "Meet me outside.", "We should go now."]
        var body = ext == "vtt" ? "WEBVTT\n\n" : ""
        for (index, text) in entries.enumerated() {
            let start = 2 * index + 1, end = start + 1
            for layer in 1...2 {
                switch ext {
                case "ass":
                    body += "Dialogue: 0,0:00:0\(start).00,0:00:0\(end).00,Default,,0,0,0,,{\\bord\(layer)}\(text)\n"
                case "vtt":
                    body += "00:00:0\(start).000 --> 00:00:0\(end).000\n<c.layer\(layer)>\(text)</c>\n\n"
                default:
                    body += "\(2*index+layer)\n00:00:0\(start),000 --> 00:00:0\(end),000\n\u{200b}\(text)\u{200b}\n\n"
                }
            }
        }
        let input = Data(body.utf8)
        try input.write(to: source)
        var config = SubtitlePolishConfig()
        config.aiEnabled = true
        config.bilingual = true
        for retry in [false, true] {
            let requests = Requests()
            let result = try #require(await Engine.process(videoURL: video, config: config, mode: .translate,
                preservePreviousTranslation: retry, movieSubtitleLookup: MovieSubtitleLookup(fetch: { _,_ in nil }),
                aiTranslator: { lines, _, _ in (await requests.translate(lines), true) }))
            #expect(result.status == .success)
            let sent = await requests.received
            #expect(sent.count == entries.count)
            let output = try #require(result.outputURL)
            let cues = Engine.parseASSCues(try String(contentsOf: output, encoding: .utf8))
            #expect(cues.map(\.startMs) == [1000, 3000, 5000])
            #expect(cues.map(\.endMs) == [2000, 4000, 6000])
            #expect(cues.compactMap(\.secondaryText) == entries)
            #expect(try Data(contentsOf: source) == input)
            #expect(try Data(contentsOf: Engine.backupURL(for: source)) == input)
        }
    }
}
