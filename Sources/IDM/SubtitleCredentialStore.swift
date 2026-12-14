import Foundation
import LocalAuthentication
import Security

enum SubtitleKeyAccess {
    case launch, userInitiated
}

/// Only references belong in preferences. The test runner never opens a real user's vault.
protocol SubtitleSecretVault {
    func put(_ value: String, account: String) throws
    func read(_ account: String, access: SubtitleKeyAccess) throws -> String
    func remove(_ account: String) throws
}

/// IDM 的存量条目在 macOS 文件钥匙串中。仅设置 LAContext 不能禁止其授权对话框。
/// 同步读取限定在凭据锁内，不跨越异步调用，不改变钥匙串条目的访问权限。
enum SubtitleKeychainRead {
    enum Failure: Error { case interactionUnavailable }

    static func requireUnlocked(_ keychain: SecKeychain) throws {
        var status = SecKeychainStatus()
        guard SecKeychainGetStatus(keychain, &status) == errSecSuccess,
              status & UInt32(kSecUnlockStateStatus) != 0 else { throw Failure.interactionUnavailable }
    }

    static func unlockedDefault() throws -> SecKeychain {
        var keychain: SecKeychain?
        guard SecKeychainCopyDefault(&keychain) == errSecSuccess, let keychain else {
            throw Failure.interactionUnavailable
        }
        try requireUnlocked(keychain)
        return keychain
    }

    static func perform<T>(_ access: SubtitleKeyAccess, _ read: (LAContext?) throws -> T) throws -> T {
        guard access == .launch else { return try read(nil) }
        let context = LAContext()
        context.interactionNotAllowed = true
        var previous = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw Failure.interactionUnavailable
        }
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try read(context)
    }
}

/// 临时签名的应用升级后代码身份会变化。记录的是哪一版已成功读取过该引用，
/// 仅用于决定是否尝试自动恢复，实际授权始终由系统钥匙串判断。
struct SubtitleReadReceipt {
    let defaults: UserDefaults
    let identity: Data?

    static let currentIdentity: Data? = {
        var code: SecCode?
        var disk: SecStaticCode?
        var info: CFDictionary?
        let flags = SecCSFlags()
        guard SecCodeCopySelf(flags, &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, flags, &disk) == errSecSuccess, let disk,
              SecCodeCopySigningInformation(disk, flags, &info) == errSecSuccess,
              let attributes = info as? [String: Any] else { return nil }
        return attributes[kSecCodeInfoUnique as String] as? Data
    }()

    private func key(_ account: String) -> String { "subtitleKeyLastReader." + account }

    func canRestore(_ account: String) -> Bool {
        guard let identity, !identity.isEmpty else { return false }
        return defaults.data(forKey: key(account)) == identity
    }

    func remember(_ account: String) { defaults.set(identity, forKey: key(account)) }
    func forget(_ account: String) { defaults.removeObject(forKey: key(account)) }
}

private struct DeviceSubtitleVault: SubtitleSecretVault {
    enum Failure: Error { case inaccessible }
    private let receipt = SubtitleReadReceipt(defaults: .standard, identity: SubtitleReadReceipt.currentIdentity)
    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.git-qiaozq.idm.subtitles",
         kSecAttrAccount as String: account]
    }
    func put(_ value: String, account: String) throws {
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.inaccessible }
    }
    func read(_ account: String, access: SubtitleKeyAccess) throws -> String {
        var item = query(account)
        if access == .launch {
            guard receipt.canRestore(account) else { throw Failure.inaccessible }
            item[kSecMatchSearchList as String] = [try SubtitleKeychainRead.unlockedDefault()]
        }
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = try SubtitleKeychainRead.perform(access) { context in
            if let context { item[kSecUseAuthenticationContext as String] = context }
            return SecItemCopyMatching(item as CFDictionary, &result)
        }
        guard status == errSecSuccess,
              let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            if access == .userInitiated { receipt.forget(account) }
            throw Failure.inaccessible
        }
        if access == .userInitiated { receipt.remember(account) }
        return value
    }
    func remove(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.inaccessible }
        receipt.forget(account)
    }
}

final class SubtitleCredentialStore: @unchecked Sendable {
    static let live: SubtitleCredentialStore? = {
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier == "io.github.git-qiaozq.idm",
              NSClassFromString("XCTestCase") == nil else { return nil }
        let original = DeviceSubtitleVault()
        if let digest = Bundle.main.object(forInfoDictionaryKey: "IDMSubtitleHelperSHA256") as? String {
            let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/idm-subtitle-keychain")
            return SubtitleCredentialStore(defaults: .standard, vault:
                DevelopmentSubtitleVault(helper: helper, digest: digest, original: original))
        }
        return SubtitleCredentialStore(defaults: .standard, vault: original)
    }()
    static let key = "subtitlePolishConfig"
    // While earlier builds still have plaintext, only write sanitized settings to a separate slot.
    static let preferencesKey = key + ".preferences"
    private enum Failure: Error { case mismatch, corrupt, writeFailed }
    enum Source { case typed(String), saved }
    private struct Access {
        let token = UUID()
        let endpoint: String
        let secret: String
    }
    private let defaults: UserDefaults
    private let vault: any SubtitleSecretVault
    private let metadata = NSLock()
    private let credentials = NSLock()
    // Never encode an Access. The queue holds an opaque token, not a key or a capability to open Keychain.
    private var sessions = [String: Access]()
    private var skipped = Set<String>()
    private var failed = Set<String>()
    private var corrupt = false
    private var attemptedRestore = false

    init(defaults: UserDefaults, vault: any SubtitleSecretVault) {
        self.defaults = defaults
        self.vault = vault
    }

    private func decoded(_ key: String) throws -> SubtitlePolishConfig {
        guard let bytes = defaults.data(forKey: key) else { throw Failure.corrupt }
        return try JSONDecoder().decode(SubtitlePolishConfig.self, from: bytes)
    }

    private func stored() throws -> SubtitlePolishConfig {
        guard defaults.object(forKey: Self.key) != nil else { return .init() }
        var original = try decoded(Self.key)
        // Existing custom keys can only be used with the address that was selected when saved.
        if original.customKeyEndpoint == nil, original.provider == .custom,
           original.apiKeys["custom"] != nil, original.secureKeyRefs?["custom"] == nil {
            original.customKeyEndpoint = original.serviceEndpoint
        }
        guard original.containsLegacyKeys, defaults.object(forKey: Self.preferencesKey) != nil else { return original }
        var current = try decoded(Self.preferencesKey)
        current.apiKey = original.apiKey
        current.apiKeys = original.apiKeys
        current.secureKeyRefs = original.secureKeyRefs
        current.customKeyEndpoint = original.customKeyEndpoint
        return current
    }

    // 普通配置读取不访问钥匙串。只有应用启动和用户操作可以启用密钥。
    func load() -> SubtitlePolishConfig {
        metadata.withLock {
            do {
                var value = try stored()
                value.legacyProviders = Set(value.apiKeys.compactMap { $0.value.isEmpty ? nil : $0.key })
                value.apiKey = ""
                value.apiKeys = [:]
                value.sessionTokens = sessions.mapValues(\.token)
                if sessions["custom"]?.endpoint != value.serviceEndpoint { value.sessionTokens["custom"] = nil }
                value.sessionEndpoint = value.serviceEndpoint
                corrupt = false
                return value
            } catch {
                corrupt = true
                return .init()
            }
        }
    }

    private func commit(_ value: SubtitlePolishConfig, to key: String) throws {
        let bytes = try JSONEncoder().encode(value)
        let before = defaults.data(forKey: key)
        defaults.set(bytes, forKey: key)
        guard defaults.data(forKey: key) == bytes else {
            if let before { defaults.set(before, forKey: key) } else { defaults.removeObject(forKey: key) }
            throw Failure.writeFailed
        }
    }

    // A stale settings snapshot never replaces credentials. Ignore caller-supplied keys and refs.
    func save(_ desired: SubtitlePolishConfig) -> Bool {
        metadata.withLock {
            do {
                let old = try stored()
                var value = desired
                value.apiKey = ""
                value.apiKeys = [:]
                value.secureKeyRefs = old.containsLegacyKeys ? nil : old.secureKeyRefs
                value.customKeyEndpoint = old.containsLegacyKeys ? nil : old.customKeyEndpoint
                if value.provider == .custom, value.serviceEndpoint == nil { value.baseURL = "" }
                try commit(value, to: old.containsLegacyKeys ? Self.preferencesKey : Self.key)
                if old.aiEnabled && !value.aiEnabled { sessions.removeAll() }
                if old.provider == .custom, value.provider == .custom, old.serviceEndpoint != value.serviceEndpoint {
                    sessions["custom"] = nil
                }
                return true
            } catch {
                corrupt = true
                return false
            }
        }
    }

    private func reference(in value: SubtitlePolishConfig, id: String) throws -> String? {
        guard let ref = value.secureKeyRefs?[id] else { return nil }
        guard ref.hasPrefix(id + "."), UUID(uuidString: String(ref.dropFirst(id.count + 1))) != nil,
              value.secureKeyRefs?.values.filter({ $0 == ref }).count == 1 else { throw Failure.corrupt }
        return ref
    }

    func hasWarning(for config: SubtitlePolishConfig) -> Bool {
        metadata.withLock { corrupt || failed.contains(config.consentScope) }
    }

    /// Claims the prompt for a foreground user action only. Declining is remembered in RAM.
    func offerOnce(_ config: SubtitlePolishConfig, manual: Bool = false) -> Bool {
        guard config.canRequestKey && !config.isConfiguredForAI else { return false }
        return metadata.withLock { skipped.insert(config.consentScope).inserted || manual }
    }

    func skip(_ config: SubtitlePolishConfig) {
        metadata.withLock {
            let id = config.provider.rawValue
            if sessions[id]?.token == config.sessionToken { sessions[id] = nil }
            skipped.insert(config.consentScope)
            failed.remove(config.consentScope)
        }
    }

    /// Background work may only use the exact session it was submitted under.
    func sessionKey(_ config: SubtitlePolishConfig) -> String? {
        metadata.withLock {
            guard let session = sessions[config.provider.rawValue],
                  session.token == config.sessionToken, session.endpoint == config.serviceEndpoint else { return nil }
            return session.secret
        }
    }

    /// 启动时只恢复当前服务明确保存到钥匙串的密钥，不自动迁移旧版明文。
    @discardableResult
    func restoreAtLaunch() -> Bool {
        let config = load()
        guard metadata.withLock({
            guard !attemptedRestore else { return false }
            attemptedRestore = true
            return config.aiEnabled && config.provider.needsAPIKey && config.canUseSavedKey
                && !config.isLegacyKey && config.sessionToken == nil && !skipped.contains(config.consentScope)
        }) else { return false }
        return activate(config, source: .saved, remember: false, restoring: true)
    }

    func use(_ config: SubtitlePolishConfig, source: Source, remember: Bool = false) -> Bool {
        activate(config, source: source, remember: remember, restoring: false)
    }

    private func activate(_ config: SubtitlePolishConfig, source: Source, remember: Bool, restoring: Bool) -> Bool {
        guard config.provider.needsAPIKey, let endpoint = config.serviceEndpoint else { return false }
        let id = config.provider.rawValue
        return credentials.withLock {
            do {
                let value = try metadata.withLock { try stored() }
                guard value.provider == config.provider, value.serviceEndpoint == endpoint, value.aiEnabled else {
                    throw Failure.mismatch
                }
                if restoring {
                    guard let ref = try reference(in: value, id: id), ref == config.secureKeyRefs?[id],
                          metadata.withLock({ sessions[id] == nil && !skipped.contains(config.consentScope) })
                    else { return false }
                }
                let secret: String
                switch source {
                case .typed(let entered):
                    secret = entered.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !secret.isEmpty, !secret.contains(where: \.isNewline) else { throw Failure.mismatch }
                    if remember {
                        guard config.provider != .custom || !config.hasStoredKey || config.canUseSavedKey else { throw Failure.mismatch }
                        try replaceLocked(config, with: secret, prior: reference(in: value, id: id))
                    }
                case .saved:
                    guard config.provider != .custom || value.customKeyEndpoint == endpoint else { throw Failure.mismatch }
                    if let ref = try reference(in: value, id: id) {
                        secret = try vault.read(ref, access: restoring ? .launch : .userInitiated)
                    } else {
                        // Never assign an unscoped key to any service.
                        guard let legacy = value.apiKeys[id], !legacy.isEmpty else { throw Failure.mismatch }
                        secret = legacy
                        if remember { try replaceLocked(config, with: legacy, prior: nil) }
                    }
                }
                guard !secret.isEmpty else { throw Failure.mismatch }
                return try metadata.withLock {
                    let live = try stored()
                    guard live.provider == config.provider, live.serviceEndpoint == endpoint, live.aiEnabled else {
                        throw Failure.mismatch
                    }
                    // 等待系统授权期间，用户可能已暂停使用或更换服务。
                    if restoring {
                        guard sessions[id] == nil, !skipped.contains(config.consentScope),
                              try reference(in: live, id: id) == config.secureKeyRefs?[id],
                              config.provider != .custom || live.customKeyEndpoint == endpoint
                        else { return false }
                    }
                    sessions[id] = Access(endpoint: endpoint, secret: secret)
                    skipped.remove(config.consentScope)
                    failed.remove(config.consentScope)
                    return true
                }
            } catch {
                metadata.withLock {
                    if sessions[id]?.token == config.sessionToken { sessions[id] = nil }
                    skipped.insert(config.consentScope)
                    failed.insert(config.consentScope)
                }
                return false
            }
        }
    }

    func forget(_ config: SubtitlePolishConfig) -> Bool {
        guard config.provider.needsAPIKey, config.canUseSavedKey else { return false }
        return credentials.withLock {
            do {
                let value = try metadata.withLock { try stored() }
                guard value.provider == config.provider, value.serviceEndpoint == config.serviceEndpoint else { throw Failure.mismatch }
                try replaceLocked(config, with: nil, prior: reference(in: value, id: config.provider.rawValue))
                metadata.withLock {
                    sessions[config.provider.rawValue] = nil
                    skipped.insert(config.consentScope)
                    failed.remove(config.consentScope)
                }
                return true
            } catch { return false }
        }
    }

    /// Stage and verify just this service. Never drop an old secret on denied access.
    private func replaceLocked(_ config: SubtitlePolishConfig, with secret: String?, prior: String?) throws {
        let id = config.provider.rawValue
        var staged: String?
        do {
            if let secret {
                let ref = id + "." + UUID().uuidString
                try vault.put(secret, account: ref)
                staged = ref
                guard try vault.read(ref, access: .userInitiated) == secret else { throw Failure.mismatch }
            }
            try metadata.withLock {
                var next = try stored()
                guard next.provider == config.provider, next.serviceEndpoint == config.serviceEndpoint,
                      try reference(in: next, id: id) == prior else { throw Failure.mismatch }
                var refs = next.secureKeyRefs ?? [:]
                refs[id] = staged
                next.secureKeyRefs = refs.isEmpty ? nil : refs
                if config.provider == .custom { next.customKeyEndpoint = secret == nil ? nil : config.serviceEndpoint }
                next.apiKeys[id] = nil
                let before = defaults.data(forKey: Self.key)
                try commit(next, to: Self.key)
                do {
                    if let prior { try vault.remove(prior) }
                } catch {
                    if let before { defaults.set(before, forKey: Self.key) }
                    throw error
                }
                if !next.containsLegacyKeys { defaults.removeObject(forKey: Self.preferencesKey) }
            }
        } catch {
            if let staged { try? vault.remove(staged) }
            throw error
        }
    }
}

private extension SubtitlePolishConfig {
    var containsLegacyKeys: Bool { !apiKey.isEmpty || !apiKeys.isEmpty }
}
