import Foundation
import Testing
@testable import IDM

struct QuarkDownloadTests {
    private let cdn = "https://cdn.drive.quark.cn/sample.bin"

    private func response(_ field: String, origin: String = "https://drive-pc.quark.cn",
                          header: String = "Set-Cookie") throws -> HTTPURLResponse {
        let url = try #require(URL(string: origin + "/1/clouddrive/file/download"))
        return try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/2",
                                            headerFields: [header: field]))
    }

    @Test func firstRequestIncludesSessionIssuedWithDownloadLink() throws {
        let reply = try response("__puus=fixture==; Max-Age=600; Domain=quark.cn; Path=/")
        let cookie = QuarkShareAPI.downloadCookie(login: "sample=a=b", response: reply)
        let headers = QuarkShareAPI.downloadHeaders(cookie: cookie, url: cdn)
        #expect(headers == ["Cookie": "sample=a=b; __puus=fixture==",
                            "Referer": QuarkShareAPI.referer, "User-Agent": QuarkShareAPI.pcUserAgent])
    }

    @Test func refreshedSessionReplacesAllStaleCopiesOnly() throws {
        let reply = try response("__puus=new; Domain=.quark.cn; Path=/; Secure; HttpOnly")
        let login = "__puus=first; sample=keep;__puus=second; __puus_extra=also"
        let cookie = QuarkShareAPI.downloadCookie(login: login, response: reply)
        #expect(cookie == "sample=keep; __puus_extra=also; __puus=new")
    }

    @Test func missingOrUnrelatedCookiesLeaveLoginAlone() throws {
        let login = "sample=keep; __puus=existing"
        #expect(QuarkShareAPI.downloadCookie(login: login, response: nil) == login)
        for field in ["other=value; Domain=quark.cn; Path=/", "__puus=local; Path=/",
                      "__puus=api; Domain=quark.cn; Path=/api"] {
            let reply = try response(field)
            #expect(QuarkShareAPI.downloadCookie(login: login, response: reply) == login)
        }
    }

    @Test func expiredSessionIsRemoved() throws {
        let reply = try response("__puus=expired; Domain=quark.cn; Path=/; Expires=Thu, 01 Jan 1970 00:00:00 GMT")
        #expect(QuarkShareAPI.downloadCookie(login: "sample=keep; __puus=old", response: reply) == "sample=keep")
    }

    @Test func zeroLifetimeAndEmptyValuesClearTheSession() throws {
        for field in ["__puus=old; Max-Age=0; Domain=quark.cn; Path=/", "__puus=; Domain=quark.cn; Path=/"] {
            let reply = try response(field)
            #expect(QuarkShareAPI.downloadCookie(login: "sample=keep; __puus=old", response: reply) == "sample=keep")
        }
    }

    @Test func lastSessionWinsInCombinedHTTP2Header() throws {
        let field = "__puus=first; Domain=quark.cn; Path=/; Expires=Wed, 09 Jun 2038 10:18:14 GMT, "
            + "other=ignored; Domain=quark.cn; Path=/, __puus=last; Domain=QUARK.CN; Path=/"
        let reply = try response(field, origin: "HTTPS://DRIVE-PC.QUARK.CN", header: "set-cookie")
        #expect(QuarkShareAPI.downloadCookie(login: "sample=keep", response: reply) == "sample=keep; __puus=last")
    }

    @Test func onlySecureDriveAPIResponsesCanRefreshTheSession() throws {
        for origin in ["http://drive-pc.quark.cn", "https://pan.quark.cn", "https://drive-pc.quark.cn.example.org"] {
            let reply = try response("__puus=new; Domain=quark.cn; Path=/", origin: origin)
            #expect(QuarkShareAPI.downloadCookie(login: "__puus=old", response: reply) == "__puus=old")
        }
    }

    @Test func mergeDropsBlankSegmentsAndTrailingSeparator() throws {
        let reply = try response("__puus=new; Domain=quark.cn; Path=/")
        let login = " sample=keep; \t; \n __puus=old;  ; other=a=b; "
        #expect(QuarkShareAPI.downloadCookie(login: login, response: reply) == "sample=keep; other=a=b; __puus=new")
    }

    @Test func secureQuarkHostsAcceptEquivalentURLForms() {
        for url in ["https://cdn.drive.quark.cn:443/a", "HTTPS://CDN.DRIVE.QUARK.CN/b",
                    "https://cdn.quark.cn./c", "https://quark.cn/"] {
            #expect(QuarkShareAPI.downloadHeaders(cookie: "sample=keep", url: url)["Cookie"] == "sample=keep")
        }
    }

    @Test func credentialsStayOnSecureQuarkHosts() {
        let publicHeaders = ["Referer": QuarkShareAPI.referer, "User-Agent": QuarkShareAPI.pcUserAgent]
        #expect(QuarkShareAPI.downloadHeaders(cookie: "", url: cdn) == publicHeaders)
        for url in ["http://cdn.drive.quark.cn/a", "https://quark.cn.example.org/b", "https://fakequark.cn/c"] {
            #expect(QuarkShareAPI.downloadHeaders(cookie: "sample=keep", url: url) == publicHeaders)
        }
    }
}
