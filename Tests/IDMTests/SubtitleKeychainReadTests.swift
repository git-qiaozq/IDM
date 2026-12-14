import Foundation
import LocalAuthentication
import Security
import Testing
@testable import IDM

struct SubtitleKeychainReadTests {
    private enum Denied: Error { case denied }

    @Test func launchRequiresAPreviousReadByThisBuildForTheExactAccount() throws {
        let suite = "idm.test.reader." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let previous = SubtitleReadReceipt(defaults: defaults, identity: Data([1]))
        let updated = SubtitleReadReceipt(defaults: defaults, identity: Data([2]))
        let unknown = SubtitleReadReceipt(defaults: defaults, identity: nil)
        let account = UUID().uuidString
        #expect(!unknown.canRestore(account) && !previous.canRestore(account))
        previous.remember(account)
        #expect(previous.canRestore(account))
        #expect(!previous.canRestore("other") && !updated.canRestore(account))
        updated.remember(account)
        #expect(updated.canRestore(account) && !previous.canRestore(account))
        updated.forget(account)
        #expect(!updated.canRestore(account))
    }

    /// 只检查进程的交互设置，不查找或创建任何钥匙串条目。
    @Test func silentReadsRestoreInteractionAfterSuccessAndFailure() throws {
        func interaction() -> Bool {
            var flag = DarwinBoolean(false)
            #expect(SecKeychainGetUserInteractionAllowed(&flag) == errSecSuccess)
            return flag.boolValue
        }
        let before = interaction()
        try SubtitleKeychainRead.perform(.launch) { context in
            #expect(context?.interactionNotAllowed == true)
            #expect(!interaction())
            try SubtitleKeychainRead.perform(.launch) { _ in
                #expect(!interaction())
            }
            #expect(!interaction())
        }
        #expect(interaction() == before)
        do {
            try SubtitleKeychainRead.perform(.launch) { _ in
                #expect(!interaction())
                throw Denied.denied
            }
            Issue.record("读取失败应由凭据管理器处理")
        } catch Denied.denied {}
        #expect(interaction() == before)
        try SubtitleKeychainRead.perform(.userInitiated) { context in
            #expect(context == nil)
            #expect(interaction() == before)
        }
    }
}
