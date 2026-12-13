import Foundation
import Testing
@testable import IDM

struct BaiduAuthTests {
    @Test func parsesVersionAndStripsSkillUpgradeBanner() {
        let raw = "bdpan 3.9.0 | ⚠️ Skill 版本提示：授权流程已升级。需使用 baidu-drive >= v1.7.8。\n"
        #expect(BaiduDownloads.parseVersion(raw) == "3.9.0")
        #expect(BaiduDownloads.parseVersion("bdpan 3.10.2\n") == "3.10.2")
        #expect(BaiduDownloads.meetsUnifiedAuthVersion("3.9.0"))
        #expect(BaiduDownloads.meetsUnifiedAuthVersion("3.12.1"))
        #expect(BaiduDownloads.meetsUnifiedAuthVersion("4.0.0"))
        #expect(!BaiduDownloads.meetsUnifiedAuthVersion("3.8.4"))
        #expect(!BaiduDownloads.meetsUnifiedAuthVersion(nil))
    }

    @Test func verifiesOfficialInstallerChecksumsAndRejectsTampering() throws {
        #expect(BaiduDownloads.installerChecksum(for: "darwin-arm64")?.count == 64)
        #expect(BaiduDownloads.installerChecksum(for: "darwin-amd64")?.count == 64)
        #expect(BaiduDownloads.installerChecksum(for: "unknown-arch") == nil)

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("bdpan-tamper-\(UUID().uuidString)")
        try Data("not-an-official-installer".utf8).write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        #expect(!BaiduDownloads.verifyInstallerChecksum(fileURL: temp, platformKey: "darwin-arm64"))
    }

    @Test func validatesTrustedBaiduAuthURLs() {
        let valid = URL(string: "https://pan.baidu.com/union/oauth/authorize?client_id=abc&response_type=cli")!
        let validSub = URL(string: "https://openapi.baidu.com/oauth/2.0/authorize?response_type=cli")!
        let http = URL(string: "http://pan.baidu.com/union/oauth/authorize")!
        let spoof = URL(string: "https://pan.baidu.com.example.org/union/oauth/authorize")!
        let local = URL(string: "file:///tmp/oauth")!

        #expect(BaiduDownloads.isTrustedAuthURL(valid))
        #expect(BaiduDownloads.isTrustedAuthURL(validSub))
        #expect(!BaiduDownloads.isTrustedAuthURL(http))
        #expect(!BaiduDownloads.isTrustedAuthURL(spoof))
        #expect(!BaiduDownloads.isTrustedAuthURL(local))
    }

    @Test func parsesUnifiedLoginProtocolResponses() {
        let okJSON = Data(#"{"code":0,"data":{"status":"authenticated","message":"登录成功"},"error":""}"#.utf8)
        #expect(BaiduDownloads.parseLoginResponse(stdout: okJSON, stderr: nil, exitCode: 0) == .authenticated(message: "登录成功"))
        // 非 0 退出码即使 JSON code=0 也不能算已认证
        if case .authenticated = BaiduDownloads.parseLoginResponse(stdout: okJSON, stderr: nil, exitCode: 1) {
            Issue.record("Expected non-zero exit code to be rejected")
        }

        let authURL = "https://pan.baidu.com/union/oauth/authorize?client_id=123&key=secret_key&response_type=cli"
        let reqJSON = Data(#"{"code":2,"data":{"status":"authorization_required","message":"请完成授权","auth_url":"\#(authURL)"},"error":"请完成授权"}"#.utf8)
        #expect(BaiduDownloads.parseLoginResponse(stdout: reqJSON, stderr: nil, exitCode: 1) == .authorizationRequired(authURL: URL(string: authURL)!, message: "请完成授权"))

        let evilReqJSON = Data(#"{"code":2,"data":{"status":"authorization_required","auth_url":"https://evil.example/phish?key=secret"}}"#.utf8)
        if case .authorizationRequired = BaiduDownloads.parseLoginResponse(stdout: evilReqJSON, stderr: nil, exitCode: 1) {
            Issue.record("Untrusted auth_url host must be rejected")
        }

        let confirmJSON = Data(#"{"code":2,"data":{"status":"confirmation_required","message":"请确认安全须知"}}"#.utf8)
        #expect(BaiduDownloads.parseLoginResponse(stdout: confirmJSON, stderr: nil, exitCode: 1) == .confirmationRequired(message: "请确认安全须知"))

        let leakErrJSON = Data(#"{"code":1,"error":"请求失败 https://pan.baidu.com/union/oauth?key=secret_token 请重试"}"#.utf8)
        if case .failed(let msg) = BaiduDownloads.parseLoginResponse(stdout: leakErrJSON, stderr: nil, exitCode: 1) {
            #expect(!msg.contains("secret_token"))
        } else {
            Issue.record("Expected failed result")
        }
    }

    @Test func accountStatusUsesNonDestructiveWhoamiWhenLoggedOut() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bdpan-whoami-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("bdpan")
        let script = """
        #!/bin/sh
        root="$(dirname "$0")"
        if [ "$1" = "--version" ]; then
            printf 'bdpan 3.9.0 | ⚠️ Skill 版本提示：授权流程已升级\\n'
            exit 0
        fi
        if [ "$1" = "whoami" ]; then
            printf '{"authenticated":false,"has_valid_token":false}'
            exit 0
        fi
        if [ "$1" = "quota" ]; then
            touch "$root/quota-called"
            printf '{"code":2,"data":{"status":"confirmation_required"}}'
            exit 1
        fi
        exit 1
        """
        try Data(script.utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)

        let status = await BaiduDownloads.checkAccountStatus(executable: helper)
        #expect(status.version == "3.9.0")
        #expect(!status.authorized)
        #expect(status.needsLogin)
        #expect(!status.needsUpgrade)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("quota-called").path))
    }

    @Test func endToEndLoginClaimQuotaAndLogoutFlow() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bdpan-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("bdpan")
        let script = #"""
        #!/bin/sh
        root="$(dirname "$0")"
        if [ "$1" = "--version" ]; then
            printf 'bdpan 3.9.0\n'
            exit 0
        fi
        if [ "$1" = "login" ]; then
            for arg in "$@"; do
                if [ "$arg" = "--help" ]; then
                    printf 'Flags: --auth-confirmed --auth-flow string\n'
                    exit 0
                fi
            done
            confirmed=no
            for arg in "$@"; do
                [ "$arg" = "--auth-confirmed" ] && confirmed=yes
            done
            if [ -f "$root/authed" ]; then
                printf '{"code":0,"data":{"status":"authenticated","message":"已登录"},"error":""}'
                exit 0
            fi
            if [ -f "$root/web-approved" ]; then
                rm -f "$root/web-approved"
                touch "$root/authed"
                printf '{"code":0,"data":{"status":"authenticated","message":"登录成功"},"error":""}'
                exit 0
            fi
            if [ "$confirmed" = "yes" ]; then
                touch "$root/pending"
                printf '{"code":2,"data":{"status":"authorization_required","auth_url":"https://pan.baidu.com/union/oauth/authorize?client_id=test&key=k1&response_type=cli","message":"请打开链接"}}'
                exit 1
            fi
            printf '{"code":2,"data":{"status":"confirmation_required","message":"需确认"}}'
            exit 1
        fi
        if [ "$1" = "whoami" ]; then
            if [ -f "$root/authed" ]; then
                printf '{"authenticated":true,"has_valid_token":true}'
            else
                printf '{"authenticated":false,"has_valid_token":false}'
            fi
            exit 0
        fi
        if [ "$1" = "quota" ]; then
            if [ -f "$root/authed" ]; then
                printf '{"code":0,"data":{"free_bytes":824633720832,"free_display":"768.00 GiB"},"error":""}'
                exit 0
            fi
            printf '{"code":2,"data":{"status":"confirmation_required"}}'
            exit 1
        fi
        if [ "$1" = "logout" ]; then
            rm -f "$root/authed" "$root/pending" "$root/web-approved"
            printf '{"code":0,"data":{"success":true}}'
            exit 0
        fi
        exit 1
        """#
        try Data(script.utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)

        #expect(BaiduDownloads.supportsUnifiedLogin(executable: helper))

        let step1 = await BaiduDownloads.startLogin(executable: helper, confirmed: true)
        guard case .authorizationRequired(let url, _) = step1 else {
            Issue.record("Expected authorizationRequired, got \(step1)")
            return
        }
        #expect(url.host == "pan.baidu.com")

        // 模拟用户在网页点击了「确认授权」
        try Data().write(to: root.appendingPathComponent("web-approved"))

        let claimed = await BaiduDownloads.claimLogin(executable: helper)
        #expect(claimed == .authenticated(message: "登录成功"))

        let authedStatus = await BaiduDownloads.checkAccountStatus(executable: helper)
        #expect(authedStatus.authorized)
        #expect(authedStatus.freeBytes == 824633720832)
        #expect(authedStatus.message.contains("768.00 GiB"))

        let loggedOut = await BaiduDownloads.logout(executable: helper)
        #expect(loggedOut)

        let afterLogout = await BaiduDownloads.checkAccountStatus(executable: helper)
        #expect(!afterLogout.authorized)
        #expect(afterLogout.needsLogin)
    }

    @Test func previewShareReportsCleanUnauthorizedErrorWhenNotSignedIn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bdpan-preview-unauth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("bdpan")
        let script = """
        #!/bin/sh
        printf '{"code":2,"data":{"status":"confirmation_required","message":"授权前请先确认安全须知\\n添加 --auth-confirmed"},"error":"授权前请先确认安全须知\\n添加 --auth-confirmed"}'
        exit 1
        """
        try Data(script.utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)

        do {
            _ = try await BaiduDownloads.previewShare(url: URL(string: "https://pan.baidu.com/s/1demo?pwd=abcd")!, executable: helper)
            Issue.record("Expected previewShare to throw when unauthenticated")
        } catch let err as NSError {
            #expect(err.code == 2)
            #expect(!err.localizedDescription.contains("--auth-confirmed"))
        }
    }
}
