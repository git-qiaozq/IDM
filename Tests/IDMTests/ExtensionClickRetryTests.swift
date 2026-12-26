import Foundation
import Testing
@testable import IDM

struct ExtensionClickRetryTests {
    @Test @MainActor func sameClickRetriesOnceAndNewClickStillOpensConfirmation() async throws {
        var calls: [String] = []
        let gateway = Gateway(store: nil, token: "test", handoffReady: { true }) { url, _, _, _, _ in calls.append(url) }
        func request(_ path: String, _ fields: [String:String]) throws -> Gateway.Request {
            let data = try JSONSerialization.data(withJSONObject: fields)
            let head = "POST \(path) HTTP/1.1\r\nOrigin: \(Gateway.extensionOrigin)\r\nContent-Length: \(data.count)\r\n\r\n"
            return try #require(Gateway.Request(Data(head.utf8) + data))
        }
        let ping = try await gateway.handle(request("/extension/ping", [:]))
        let info = try #require(JSONSerialization.jsonObject(with: ping.1) as? [String:Any])
        #expect(info["manualRetryVersion"] as? Int == 1)
        let epoch = try #require(info["browserHandoffEpoch"] as? String)
        let url = "https://example.org/video.mp4"
        let fields = ["url": url, "manualClickId": UUID().uuidString, "browserHandoffEpoch": epoch]
        func status(_ changes: [String:String] = [:]) async throws -> Int {
            try await gateway.handle(request("/extension/add", fields.merging(changes) { _, v in v })).0
        }
        #expect(try await status() == 200)
        #expect(try await status() == 200)
        #expect(try await status(["url":"https://example.org/other.mp4"]) == 409)
        #expect(try await status(["browserHandoffEpoch":UUID().uuidString]) == 409)
        #expect(try await status(["browserHandoffId":UUID().uuidString]) == 400)
        #expect(try await status(["manualClickId":"bad"]) == 400)
        #expect(calls == [url])
        #expect(try await status(["manualClickId":UUID().uuidString]) == 200)
        #expect(calls == [url, url])
    }
}
