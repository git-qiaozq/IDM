import Foundation
import Testing
@testable import IDM

struct IINAPlaybackTests {
    private let video = URL(fileURLWithPath: "/tmp/IDM – Demo, 01.mp4")
    private let ass = URL(fileURLWithPath: "/tmp/IDM – Demo, 01.zh-en.ass")
    private var player: IINAPlayback {
        IINAPlayback(application: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".app"),
                     video: video, subtitle: ass)
    }

    private func track(_ id: Int, _ url: URL?, selected: Bool = false, type: String = "sub") -> [String: Any] {
        var t: [String: Any] = ["id": id, "type": type, "external": url != nil, "selected": selected]
        t["external-filename"] = url?.path
        return t
    }

    @Test(arguments: [1, 2, 7])
    func selectsMatchingFileAfterDiscoveryRegardlessOfTrackNumber(_ id: Int) throws {
        var queries = 0, selections = [Int]()
        try player.selectSubtitle(using: { args in
            if args[0] as? String == "get_property" {
                if args[1] as? String == "path" { return video.path }
                queries += 1
                if queries == 1 { return [track(4, nil, selected: true)] }
                return [track(4, nil, selected: true), track(3, ass, type: "audio"),
                        track(5, URL(fileURLWithPath: "/other/" + ass.lastPathComponent)),
                        track(id, URL(fileURLWithPath: "/private" + ass.path))]
            }
            #expect(args[0] as? String == "set_property")
            #expect(args[1] as? String == "sid")
            selections.append(try #require(args[2] as? Int))
            return nil
        }, wait: {})
        #expect(queries == 3)
        #expect(selections == [id])
    }

    @Test func alreadySelectedAndChangedVideosAreLeftAlone() throws {
        for scenario in ["already", "other", "switch", "vanished", "idle"] {
            var reads = 0
            try player.selectSubtitle(using: { args in
                #expect(args[0] as? String == "get_property")
                if args[1] as? String == "path" {
                    reads += 1
                    if scenario == "idle" { return nil }
                    if scenario == "other" || (scenario == "switch" && reads > 2) { return "/other/" + video.lastPathComponent }
                    return video.path
                }
                if scenario == "vanished" && reads > 1 { return [] }
                return [track(3, ass, selected: scenario == "already")]
            }, wait: {})
            #expect(reads <= 50)
        }
    }

    @Test func missingTrackIsAddedOnceButADeletedSubtitleIsNotLoaded() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(video.lastPathComponent)
        let sub = dir.appendingPathComponent(ass.lastPathComponent)
        try Data("movie".utf8).write(to: file)
        try Data("[Events]".utf8).write(to: sub)
        let test = IINAPlayback(application: player.application, video: file, subtitle: sub)
        var operations = [[String]]()
        for removed in [false,true] {
            if removed { try FileManager.default.removeItem(at: sub) }
            try test.selectSubtitle(using: { args in
                if args[0] as? String != "get_property" { operations.append(try #require(args as? [String])); return nil }
                if args[1] as? String == "path" { return file.path }
                return [track(1, nil, selected: true)]
            }, wait: {})
            #expect(operations == [["sub-add", IINAPlayback.playbackPath(sub), "select"]])
        }
    }

    @Test func folderAliasDoesNotChangeTheVideoName() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let actual = dir.appendingPathComponent("原目录", isDirectory: true)
        let alias = dir.appendingPathComponent("Alias", isDirectory: true)
        try fm.createDirectory(at: actual, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        try fm.createSymbolicLink(at: alias, withDestinationURL: actual)
        let real = actual.appendingPathComponent(video.lastPathComponent)
        let linked = alias.appendingPathComponent(video.lastPathComponent)
        #expect(IINAPlayback.playbackPath(linked) == IINAPlayback.playbackPath(real))
        #expect(IINAPlayback.playbackPath(linked).hasSuffix("/原目录/" + video.lastPathComponent))
    }

    @Test func embeddedFirstTrackIsSwitchedToExternalOnlyOnce() throws {
        var operations = [String]()
        var selected = 1
        try player.selectSubtitle(using: { args in
            if args[1] as? String == "path" { return video.path }
            if args[1] as? String == "track-list" { return [track(1, nil), track(2, ass)] }
            operations.append(args[0] as? String ?? "")
            selected = try #require(args[2] as? Int)
            return nil
        }, wait: {})
        #expect(operations == ["set_property"])
        #expect(selected == 2)
    }

    @Test func workspaceActivatesOnlyTheNewPlayerAndKeepsItsArguments() {
        let socket = URL(fileURLWithPath: "/tmp/IDM test/selection")
        let plan = player
        for channel in [socket, nil] {
            let config = plan.launchConfiguration(socket: channel)
            #expect(config.activates && config.createsNewApplicationInstance)
            #expect(!config.hides && !config.hidesOthers)
            #expect(config.arguments == plan.arguments(socket: channel))
            #expect(config.arguments.filter { $0 == IINAPlayback.playbackPath(video) }.count == 1)
        }
    }

    @Test func noPlayerOrWrongDirectoryUsesSystemFallback() async {
        let started = await player.launch()
        #expect(!started)
        #expect(CompletedFileAction.preferredIINALaunch(for: video, defaultApp: URL(fileURLWithPath: "/tmp/IINA.app"),
            preferredSubtitle: URL(fileURLWithPath: "/other/" + ass.lastPathComponent),
            bundleIdentifier: { _ in "com.colliderli.iina" }) == nil)
    }
}
