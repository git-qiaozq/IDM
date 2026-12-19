import Foundation
import Testing
@testable import IDM

struct WhisperTimingTests {
    private func fixture(help: String, _ body: (URL, SubtitleTranscriber.Tools) async throws -> Void) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let whisper = root.appendingPathComponent("whisper-cli")
        let script = #"""
        #!/bin/sh
        if [ "$1" = "--help" ]; then
            echo '-dtw MODEL --dtw MODEL' >&2
            echo '\#(help)' >&2
            exit 0
        fi
        dir="$(dirname "$0")"
        printf '%s\n' "$@" > "$dir/args"
        while [ "$#" -gt 1 ]; do
            if [ "$1" = "-of" ]; then out="$2"; break; fi
            shift
        done
        test -n "$out" || exit 2
        echo '{"transcription":[{"tokens":[{"text":" Hello","t_dtw":240},{"text":" world","t_dtw":290}]}]}' > "$out.json"
        """#
        try Data(script.utf8).write(to: whisper)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: whisper.path)
        let tools = SubtitleTranscriber.Tools(ffmpeg: "/usr/bin/true", whisper: whisper.path, model: "ggml-large-v3-turbo-q5_0.bin")
        try await body(root, tools)
    }

    @Test func transcriptionUsesWordTimesEvenWhenFlashAttentionDefaultsToOn() async throws {
        try await fixture(help: "-nfa, --no-flash-attn [false] disable flash attention") { root, tools in
            let movie = root.appendingPathComponent("sample.mp4")
            let outcome = try SubtitleTranscriber.transcribe(movie, tools: tools) { executable, args in
                if executable == tools.ffmpeg { return true }
                #expect(args.contains("-nfa"))
                #expect(!args.contains("-fa"))
                #expect(args.contains("-ojf") && args.contains("-osrt"))
                let flag = try #require(args.firstIndex(of: "-dtw"))
                #expect(args[flag + 1] == "large.v3.turbo")
                let prefix = args[try #require(args.firstIndex(of: "-of")) + 1]
                let raw = "1\n00:00:00,000 --> 00:00:07,000\nHello world\n"
                try Data(raw.utf8).write(to: URL(fileURLWithPath: prefix + ".srt"))
                let json = #"{"result":{"language":"en"},"transcription":[{"text":"Hello world","tokens":[{"text":" Hello","t_dtw":240},{"text":" world","t_dtw":290}]}]}"#
                try Data(json.utf8).write(to: URL(fileURLWithPath: prefix + ".json"))
                return true
            }
            guard case .generated(let url) = outcome else { Issue.record("Missing transcript"); return }
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(SubtitlePolisher.parse(text) == [.init(startMs: 2200, endMs: 3200, text: "Hello world")])
        }
    }

    @Test func rollingAudioUsesTheSameTimingFlags() async throws {
        try await fixture(help: "-nfa, --no-flash-attn") { root, tools in
            let words = await RollingSubtitlePlayback.audioWords(for: root.appendingPathComponent("clip.mp4"),
                                                                 tools: tools, durationMs: 9_000)
            #expect(words == [.init(text: "hello", start: 2400), .init(text: "world", start: 2900)])
            let args = try String(contentsOf: root.appendingPathComponent("args"), encoding: .utf8).split(separator: "\n")
            #expect(args.contains("-dtw") && args.contains("large.v3.turbo") && args.contains("-nfa"))
        }
    }

    @Test func pauseInChineseSpeechUsesTokenTimesAndKeepsEveryCharacter() throws {
        let json = #"""
        {"transcription":[{"text":"停顿以后继续说话","offsets":{"from":0,"to":9500},"tokens":[
          {"text":"[_BEG_]","t_dtw":-1},{"text":"停顿","t_dtw":260},{"text":"以后","t_dtw":320},
          {"text":"继续","t_dtw":810},{"text":"说话","t_dtw":880}]}]}
        """#
        let cues = try #require(SubtitleTranscriber.cuesFromWhisperJSON(Data(json.utf8)))
        #expect(cues.map(\.text) == ["停顿以后", "继续说话"])
        #expect(cues.map(\.startMs) == [2400, 7900])
        #expect(cues.map(\.endMs) == [3500, 9100])
    }

    @Test func wordAfterPauseStaysWithItsSentenceAcrossWhisperSegments() throws {
        let json = #"""
        {"transcription":[
          {"text":"We wait. Everything","tokens":[{"text":" We","t_dtw":732},{"text":" wait.","t_dtw":872},{"text":" Everything","t_dtw":1222}]},
          {"text":" is broken.","tokens":[{"text":" is","t_dtw":1246},{"text":" broken.","t_dtw":1314}]}
        ]}
        """#
        let cues = try #require(SubtitleTranscriber.cuesFromWhisperJSON(Data(json.utf8)))
        #expect(cues.map(\.text) == ["We wait.", "Everything is broken."])
        #expect(cues.map(\.startMs) == [7120, 12020])
        #expect(cues.map(\.endMs) == [9020, 13440])
    }

    @Test func shortCompleteRepliesAndUntimedSegmentsRemainSeparate() throws {
        let json = #"""
        {"transcription":[
          {"text":"Stop!","tokens":[{"text":" Stop!","t_dtw":100}]},
          {"text":" please","tokens":[{"text":" please","t_dtw":150}]},
          {"text":"go","offsets":{"from":1700,"to":2300}},
          {"text":" ahead.","tokens":[{"text":" ahead.","t_dtw":224}]},
          {"text":"Hello","tokens":[{"text":" Hello","t_dtw":340}]},
          {"text":"- Hi.","tokens":[{"text":" - Hi.","t_dtw":360}]}
        ]}
        """#
        let cues = try #require(SubtitleTranscriber.cuesFromWhisperJSON(Data(json.utf8)))
        #expect(cues.map(\.text) == ["Stop!", "please", "go", "ahead.", "Hello", "- Hi."])
    }

    @Test func acceptsLongOptionAloneAndFallsBackWhenHelpIsUnavailable() async throws {
        try await fixture(help: "--no-flash-attn [false]") { root, tools in
            #expect(SubtitleTranscriber.wordTimingArguments(for: tools, in: root) ==
                    ["-dtw", "large.v3.turbo", "--no-flash-attn"])
            let unavailable = SubtitleTranscriber.Tools(ffmpeg: tools.ffmpeg, whisper: "/usr/bin/false", model: tools.model)
            #expect(SubtitleTranscriber.wordTimingArguments(for: unavailable, in: root) == ["-dtw", "large.v3.turbo"])
        }
    }

    @Test func olderToolsAndUnknownModelsKeepTheOriginalFallback() async throws {
        try await fixture(help: "-fa, --flash-attn [false]") { root, tools in
            #expect(SubtitleTranscriber.wordTimingArguments(for: tools, in: root) == ["-dtw", "large.v3.turbo"])
            let unknown = SubtitleTranscriber.Tools(ffmpeg: tools.ffmpeg, whisper: tools.whisper, model: "custom.bin")
            #expect(SubtitleTranscriber.wordTimingArguments(for: unknown, in: root).isEmpty)
            let movie = root.appendingPathComponent("legacy.mp4")
            let original = "1\n00:00:01,100 --> 00:00:02,700\nHello\n"
            let outcome = try SubtitleTranscriber.transcribe(movie, tools: tools) { executable, args in
                if executable == tools.ffmpeg { return true }
                #expect(!args.contains("-nfa") && !args.contains("--no-flash-attn"))
                let prefix = args[try #require(args.firstIndex(of: "-of")) + 1]
                try Data(original.utf8).write(to: URL(fileURLWithPath: prefix + ".srt"))
                let json = #"{"transcription":[{"text":"Hello","tokens":[{"text":" Hello","t_dtw":-1}]}]}"#
                try Data(json.utf8).write(to: URL(fileURLWithPath: prefix + ".json"))
                return true
            }
            guard case .generated(let url) = outcome else { Issue.record("Missing fallback"); return }
            #expect(try String(contentsOf: url, encoding: .utf8) == original)
        }
    }
}
