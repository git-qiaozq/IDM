// 单独编译的本机开发版组件。密钥只通过父子进程的匿名管道传递。
import Foundation
import Security

private func validParent() -> Bool {
    let pid = getppid()
    guard pid > 1 else { return false }
    let flags = SecCSFlags()
    let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
    var parent: SecCode?
    var requirement: SecRequirement?
    var path: CFURL?
    var disk: SecStaticCode?
    let rule = "identifier \"io.github.git-qiaozq.idm\" and certificate leaf = H\"__IDM_SIGNER__\""
    guard SecCodeCopyGuestWithAttributes(nil, attributes, flags, &parent) == errSecSuccess, let parent,
          SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess, let requirement,
          SecCodeCheckValidity(parent, flags, requirement) == errSecSuccess,
          SecCodeCopyStaticCode(parent, flags, &disk) == errSecSuccess, let disk,
          SecCodeCopyPath(disk, flags, &path) == errSecSuccess, let path,
          let executable = Bundle.main.executableURL else { return false }
    let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let installed = ["/Applications/IDM.app", NSHomeDirectory() + "/Applications/IDM.app"]
    guard installed.contains(app.resolvingSymlinksInPath().path) else { return false }
    return (path as URL).resolvingSymlinksInPath() == app.resolvingSymlinksInPath()
        && executable.lastPathComponent == "idm-subtitle-keychain" && getppid() == pid
}

struct Request: Decodable {
    let operation: String
    let account: String
    let value: Data?
}

guard validParent() else { exit(1) }
let bytes = FileHandle.standardInput.readDataToEndOfFile()
guard bytes.count <= 65536, let request = try? JSONDecoder().decode(Request.self, from: bytes),
      let separator = request.account.firstIndex(of: "."),
      UUID(uuidString: String(request.account[request.account.index(after: separator)...])) != nil else { exit(1) }
var item: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "io.github.git-qiaozq.idm.subtitles.dev",
    kSecAttrAccount as String: request.account
]
switch request.operation {
case "put":
    guard let value = request.value, !value.isEmpty else { exit(1) }
    item[kSecValueData as String] = value
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    exit(SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? 0 : 1)
case "read":
    item[kSecReturnData as String] = true
    item[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(item as CFDictionary, &result)
    if status == errSecItemNotFound { exit(2) }
    guard status == errSecSuccess, let value = result as? Data, !value.isEmpty else { exit(1) }
    FileHandle.standardOutput.write(value)
case "remove":
    let status = SecItemDelete(item as CFDictionary)
    exit(status == errSecSuccess || status == errSecItemNotFound ? 0 : 1)
default: exit(1)
}
