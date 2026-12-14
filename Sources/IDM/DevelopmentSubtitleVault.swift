import Foundation
import CryptoKit

/// 本机开发版使用独立签名的固定组件。命令行、环境变量和日志均不携带密钥。
struct DevelopmentSubtitleVault: SubtitleSecretVault {
    private enum Failure: Error { case inaccessible, missing }
    private struct Request: Encodable {
        let operation: String
        let account: String
        let value: Data?
    }
    let helper: URL
    let digest: String
    let original: any SubtitleSecretVault

    private func perform(_ operation: String, _ account: String, value: String? = nil) throws -> Data {
        let request = Request(operation: operation, account: account, value: value.map { Data($0.utf8) })
        let bytes = try JSONEncoder().encode(request)
        guard bytes.count <= 65536, helper.resolvingSymlinksInPath().path == helper.path,
              try SHA256.hash(data: Data(contentsOf: helper)).map({ String(format: "%02x", $0) }).joined() == digest
        else { throw Failure.inaccessible }
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = helper
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: bytes)
            try input.fileHandleForWriting.close()
        } catch {
            try? input.fileHandleForWriting.close()
            throw Failure.inaccessible
        }
        let response = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationReason == .exit else { throw Failure.inaccessible }
        if task.terminationStatus == 2 { throw Failure.missing }
        guard task.terminationStatus == 0 else { throw Failure.inaccessible }
        return response
    }

    func put(_ value: String, account: String) throws {
        _ = try perform("put", account, value: value)
    }

    private func readCurrent(_ account: String) throws -> String {
        guard let value = String(data: try perform("read", account), encoding: .utf8),
              !value.isEmpty else { throw Failure.inaccessible }
        return value
    }

    func read(_ account: String, access: SubtitleKeyAccess) throws -> String {
        if access == .launch { _ = try SubtitleKeychainRead.unlockedDefault() }
        do { return try readCurrent(account) }
        catch Failure.missing {
            // 旧条目迁移可能触发系统授权和写入，留给用户主动启用时处理。
            guard access == .userInitiated else { throw Failure.missing }
            let value = try original.read(account, access: access)
            try put(value, account: account)
            do {
                guard try readCurrent(account) == value else { throw Failure.inaccessible }
                // 保留旧条目供回退使用。仅在用户删除或替换密钥时清理两份。
            } catch {
                _ = try? perform("remove", account)
                throw error
            }
            return value
        }
    }

    func remove(_ account: String) throws {
        try original.remove(account)
        _ = try perform("remove", account)
    }
}
