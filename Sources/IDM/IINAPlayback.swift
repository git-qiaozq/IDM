import AppKit
import Darwin
import Foundation

/// 仅在打开视频时校准一次选轨。IINA 会在后台加载外挂字幕后自行选择第 1 轨，
/// 这个编号可能属于内嵌字幕，不能从文件名或目录顺序推算。
struct IINAPlayback: Sendable {
    let application: URL
    let video: URL
    let subtitle: URL

    // IINA 的目录扫描使用真实目录路径。统一 /var 与 /private/var 等别名，
    // 保留最后的文件名，避免把同目录另一部视频的字幕套到当前视频上。
    static func playbackPath(_ file: URL) -> String {
        let parent = file.deletingLastPathComponent().path
        guard let resolved = realpath(parent, nil) else { return file.path }
        defer { free(resolved) }
        return (String(cString: resolved) as NSString).appendingPathComponent(file.lastPathComponent)
    }

    func arguments(socket: URL?) -> [String] {
        let stem = video.deletingPathExtension().lastPathComponent
        let tail = subtitle.deletingPathExtension().lastPathComponent.dropFirst(stem.count)
        var args = ["--no-stdin"]
        // 单横线参数只影响本次启动的 IINA 实例，避免先闪现另一份外语字幕。
        if tail.hasPrefix("."), !tail.contains(",") {
            args += ["-subAutoLoadPriorityString", String(tail)]
        }
        if let socket { args.append("--mpv-input-ipc-server=" + socket.path) }
        return args + [Self.playbackPath(video)]
    }

    // 让系统直接启动并激活播放本次视频的实例。复用旧实例会忽略本次的
    // 命令行参数，包括视频路径和专用选轨通道。
    func launchConfiguration(socket: URL?) -> NSWorkspace.OpenConfiguration {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        config.promptsUserIfNeeded = false
        config.arguments = arguments(socket: socket)
        return config
    }

    /// 返回值只表示播放器是否成功启动。校准失败也不能再打开第二个窗口。
    func launch() async -> Bool {
        let endpoint = Endpoint()
        do {
            _ = try await NSWorkspace.shared.openApplication(at: application,
                configuration: launchConfiguration(socket: endpoint?.url))
        } catch {
            endpoint?.remove()
            return false
        }
        guard let endpoint else { return true }
        DispatchQueue.global(qos: .userInitiated).async {
            let connection = endpoint.connect()
            endpoint.remove()
            if let connection { try? selectSubtitle(using: connection.command) }
        }
        return true
    }

    private func sameFile(_ value: Any?, _ expected: URL) -> Bool {
        guard let path = value as? String, path.hasPrefix("/") else { return false }
        return path == expected.path || Self.playbackPath(URL(fileURLWithPath: path)) == Self.playbackPath(expected)
    }

    func selectSubtitle(using command: ([Any]) throws -> Any?,
                        wait: () -> Void = { Thread.sleep(forTimeInterval: 0.08) }) throws {
        var targetID: Int?
        var opened = false
        var missing = 0
        let deadline = ContinuousClock.now + .seconds(4)
        for _ in 0..<50 {
            guard ContinuousClock.now < deadline else { return }
            guard let path = try command(["get_property", "path"]) as? String, !path.isEmpty else {
                if opened { return }
                wait()
                continue
            }
            guard sameFile(path, video) else { return }
            opened = true
            guard let tracks = try command(["get_property", "track-list"]) as? [[String: Any]] else {
                wait()
                continue
            }
            let match = tracks.first { track in
                track["type"] as? String == "sub" && track["external"] as? Bool == true &&
                    sameFile(track["external-filename"], subtitle)
            }
            if let match, let id = match["id"] as? Int, id > 0 {
                // 连续两次看到同一条轨道再决定，等自动匹配完成后立即交还给用户。
                if targetID == id {
                    guard match["selected"] as? Bool != true,
                          sameFile(try command(["get_property", "path"]), video) else { return }
                    _ = try command(["set_property", "sid", id])
                    return
                }
                targetID = id
            } else if targetID != nil {
                return
            } else {
                missing += 1
                // 用户关闭了自动发现或播放器漏掉了该文件时，只补载同目录已核验的双语轨。
                if missing >= 16 {
                    guard sameFile(try command(["get_property", "path"]), video),
                          let current = SubtitlePolisher.preferredPlaybackSubtitle(for: video),
                          sameFile(current.path, subtitle) else { return }
                    _ = try command(["sub-add", Self.playbackPath(subtitle), "select"])
                    return
                }
            }
            wait()
        }
    }

    // 每次启动独享一个短路径的私有目录。握手后立即移除套接字路径，无 TCP 监听。
    private struct Endpoint {
        let url: URL
        init?() {
            let dir = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
                .appendingPathComponent("idm-" + UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
            } catch { return nil }
            url = dir.appendingPathComponent("player")
        }

        func remove() {
            unlink(url.path)
            rmdir(url.deletingLastPathComponent().path)
        }

        func connect() -> Channel? {
            let deadline = ContinuousClock.now + .seconds(5)
            repeat {
                if let channel = Channel(path: url.path) { return channel }
                Thread.sleep(forTimeInterval: 0.05)
            } while ContinuousClock.now < deadline
            return nil
        }
    }

    /// mpv 的 JSON IPC 每条响应独占一行，事件可插入响应之间。限制读写时间和缓冲区大小。
    private final class Channel {
        let fd: Int32
        var buffer = Data()
        var serial = 0

        init?(path: String) {
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            let bytes = Array(path.utf8) + [0]
            guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
            let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard socket >= 0 else { return nil }
            var yes: Int32 = 1
            var timeout = timeval(tv_sec: 0, tv_usec: 500_000)
            let size = socklen_t(MemoryLayout.size(ofValue: timeout))
            guard fcntl(socket, F_SETFD, FD_CLOEXEC) == 0,
                  setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0,
                  setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
                  setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0,
                  withUnsafePointer(to: &address, { ptr in
                      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                          Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                      }
                  }) == 0 else {
                Darwin.close(socket)
                return nil
            }
            fd = socket
        }

        deinit { Darwin.close(fd) }

        func command(_ command: [Any]) throws -> Any? {
            serial += 1
            var payload = try JSONSerialization.data(withJSONObject: ["command": command, "request_id": serial])
            payload.append(10)
            let sent = payload.withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
            guard sent == payload.count else { throw CocoaError(.fileWriteUnknown) }
            let deadline = ContinuousClock.now + .seconds(1)
            while ContinuousClock.now < deadline {
                if let end = buffer.firstIndex(of: 10) {
                    let message = buffer[..<end]
                    buffer.removeSubrange(...end)
                    guard let reply = try JSONSerialization.jsonObject(with: message) as? [String: Any],
                          reply["request_id"] as? Int == serial else { continue }
                    return reply["data"]
                }
                var block = [UInt8](repeating: 0, count: 8192)
                let count = Darwin.recv(fd, &block, block.count, 0)
                guard count > 0, buffer.count + count <= 1_048_576 else { throw CocoaError(.fileReadUnknown) }
                buffer.append(contentsOf: block.prefix(count))
            }
            throw CocoaError(.fileReadUnknown)
        }
    }
}
