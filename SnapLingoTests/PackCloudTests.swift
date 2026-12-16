import Foundation
import Testing
@testable import SnapLingo

@MainActor
struct PackCloudTests {
    private final class Vault: SharingSecrets {
        var storage: [String: Data] = [:]
        var failLinks = false
        func read(_ account: String) throws -> Data? { storage[account] }
        func write(_ data: Data?, account: String) throws {
            if failLinks && account.hasPrefix("links:") { throw URLError(.cannotWriteToFile) }
            storage[account] = data
        }
    }

    private final class TestService {
        let suite = "Magpie.CloudTest." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        let vault = Vault()
        var requests: [URLRequest] = []
        var reply: (Int, Data) = (200, Data("[]".utf8))
        let origin = "https://words.example.test"
        let pack = WordPack(title: "Cafe", words: [PackWord(word: "coffee", meaning: "咖啡")])
        let id = "abcdefghijklmnopqrstuvwx"

        func client(preview: Bool = false) -> PackCloud {
            PackCloud(defaults: defaults, secrets: vault, preview: preview) { [unowned self] request in
                self.requests.append(request)
                if request.httpMethod == "DELETE" { return (200, Data()) }
                return self.reply
            }
        }

        func publishingReply(host: String? = nil) throws {
            let url = try #require(URL(string: (host ?? origin) + "/p/" + id))
            let result = PublishedPack(id: id, url: url, token: "test-revoke", title: pack.title, visibility: .unlisted)
            reply = (201, try JSONEncoder().encode(result))
        }

        func clean() { defaults.removePersistentDomain(forName: suite) }
    }

    @Test func disabledByDefaultIncludingLegacySettingsAndPreviews() async throws {
        let t = TestService()
        defer { t.clean() }
        t.defaults.set(t.origin, forKey: "packServerURL")
        let cloud = t.client()
        #expect(cloud.origin == nil)
        await #expect(throws: (any Error).self) { _ = try await cloud.catalog() }
        await #expect(throws: (any Error).self) { _ = try await cloud.publish(t.pack, visibility: .unlisted) }
        try cloud.enable(address: t.origin, invitation: "test-invite")
        #expect(t.client().origin != nil)
        let preview = t.client(preview: true)
        #expect(preview.origin == nil)
        #expect(throws: (any Error).self) { try preview.enable(address: t.origin, invitation: "") }
        try cloud.disable()
        #expect(t.client().origin == nil)
        #expect(t.vault.storage.isEmpty)
        #expect(t.requests.isEmpty)
    }

    @Test func onlyHTTPSOrigins() throws {
        let valid = try PackCloud.parseOrigin(" https://WORDS.example.test:443/ ")
        #expect(valid.absoluteString == "https://words.example.test")
        for invalid in ["", "http://words.test", "https://", "https://user@words.test",
                        "https://words.test/a", "https://words.test:0", "https://words.test?q=x",
                        "https://words.test#abc", "file:///tmp"] {
            #expect(throws: (any Error).self) { try PackCloud.parseOrigin(invalid) }
        }
    }

    @Test func catalogRequiresNoInvitationAndValidatesBeforePreview() async throws {
        let t = TestService()
        defer { t.clean() }
        let cloud = t.client()
        try cloud.enable(address: t.origin, invitation: "")
        t.reply = (200, try JSONEncoder().encode([t.pack]))
        let list = try await cloud.catalog()
        #expect(list == [t.pack])
        #expect(t.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
        await #expect(throws: (any Error).self) { _ = try await cloud.publish(t.pack, visibility: .listed) }
        #expect(t.requests.count == 1)
        t.reply = (200, try JSONEncoder().encode([WordPack(title: "", words: [])]))
        await #expect(throws: (any Error).self) { _ = try await cloud.catalog() }
    }

    @Test func publicationAndRevocationUseSeparateSecretsAndOrigins() async throws {
        let t = TestService()
        defer { t.clean() }
        let cloud = t.client()
        try cloud.enable(address: t.origin, invitation: "test-invite")
        try t.publishingReply()
        let link = try await cloud.publish(t.pack, visibility: .unlisted)
        let request = try #require(t.requests.first)
        #expect(request.url?.absoluteString == t.origin + "/api/packs")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-invite")
        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["visibility"] as? String == "unlisted")
        #expect(!String(decoding: body, as: UTF8.self).contains("test-invite"))
        #expect(try t.client().published().map(\.id) == [link.id])
        try cloud.disable()
        try cloud.enable(address: "https://other.example.test", invitation: "")
        #expect(try cloud.published().isEmpty)
        await #expect(throws: (any Error).self) { try await cloud.revoke(link) }
        #expect(t.requests.count == 1)
        try cloud.disable()
        try cloud.enable(address: t.origin, invitation: "")
        try await cloud.revoke(link)
        #expect(t.requests.last?.httpMethod == "DELETE")
        #expect(t.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer test-revoke")
        #expect(try t.client().published().isEmpty)
    }

    @Test func rejectForeignLinksAndOversizeUploads() async throws {
        let t = TestService()
        defer { t.clean() }
        let cloud = t.client()
        try cloud.enable(address: t.origin, invitation: "test-invite")
        let large = WordPack(title: "Big", words: (0..<400).map {
            PackWord(word: "word\($0)", meaning: String(repeating: "字", count: 2000))
        })
        await #expect(throws: (any Error).self) { _ = try await cloud.publish(large, visibility: .listed) }
        #expect(t.requests.isEmpty)
        try t.publishingReply(host: "https://other.example.test")
        await #expect(throws: (any Error).self) { _ = try await cloud.publish(t.pack, visibility: .unlisted) }
        #expect(try cloud.published().isEmpty)
        #expect(t.requests.map(\.httpMethod) == ["POST", "DELETE"])
        #expect(t.requests.allSatisfy { $0.url?.host == "words.example.test" })
    }

    @Test func storageFailureWithdrawsPublication() async throws {
        let t = TestService()
        defer { t.clean() }
        let cloud = t.client()
        try cloud.enable(address: t.origin, invitation: "test-invite")
        try t.publishingReply()
        t.vault.failLinks = true
        await #expect(throws: (any Error).self) { _ = try await cloud.publish(t.pack, visibility: .unlisted) }
        #expect(t.requests.map(\.httpMethod) == ["POST", "DELETE"])
        #expect(t.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer test-revoke")
        #expect(!cloud.busy)
    }
}
