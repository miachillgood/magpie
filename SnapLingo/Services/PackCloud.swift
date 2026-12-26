import Foundation
import Security

nonisolated enum PackVisibility: String, Codable, Sendable {
    case unlisted
    case listed = "public"
}

nonisolated struct PublishedPack: Codable, Identifiable, Sendable {
    let id: String
    let url: URL
    let token: String
    let title: String
    let visibility: PackVisibility
}

protocol SharingSecrets {
    func read(_ account: String) throws -> Data?
    func write(_ data: Data?, account: String) throws
}

struct SharingKeychain: SharingSecrets {
    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "MagpieSharing",
         kSecAttrAccount as String: account]
    }

    private var unavailable: PackError {
        .invalid(String(localized: "无法访问分享凭据，请解锁设备后重试。"))
    }

    func read(_ account: String) throws -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw unavailable }
        return data
    }

    func write(_ data: Data?, account: String) throws {
        let query = query(account)
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw unavailable }
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw unavailable }
    }
}

/// 邀请码和撤销令牌只能发送到原服务。任何重定向都由用户重新配置。
nonisolated private final class SharingTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func send(_ request: URLRequest) async throws -> (Int, Data) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: SharingTransport(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (http.statusCode, data)
    }
}

@MainActor @Observable
final class PackCloud {
    /// 在线分享和公开词集：要有自己的服务器才能用，第一版先不出现，只能发文件
    static let isOffered = false

    static let shared = PackCloud(defaults: .standard, secrets: SharingKeychain(),
                                  preview: SnapLingoApp.isDemoPreview, send: SharingTransport.send)
    private let defaults: UserDefaults
    private let secrets: any SharingSecrets
    private let send: (URLRequest) async throws -> (Int, Data)
    private let preview: Bool
    private static let enabledKey = "sharing.enabledOrigin"
    private(set) var origin: URL?
    private(set) var busy = false

    init(defaults: UserDefaults, secrets: any SharingSecrets, preview: Bool = false,
         send: @escaping (URLRequest) async throws -> (Int, Data)) {
        self.defaults = defaults
        self.secrets = secrets
        self.preview = preview
        self.send = send
        if !preview, let saved = defaults.string(forKey: Self.enabledKey) {
            origin = try? Self.parseOrigin(saved)
        }
    }

    static func parseOrigin(_ value: String) throws -> URL {
        let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: raw), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              ["", "/"].contains(parts.percentEncodedPath), parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443), !raw.contains("\\") else {
            throw PackError.invalid(String(localized: "请输入 HTTPS 服务地址，不含路径、账号或参数。"))
        }
        parts.scheme = "https"
        parts.host = host.lowercased()
        if parts.port == 443 { parts.port = nil }
        parts.path = ""
        guard let result = parts.url else { throw URLError(.badURL) }
        return result
    }

    func enable(address: String, invitation: String) throws {
        guard !preview, !busy, origin == nil else { throw URLError(.cancelled) }
        let url = try Self.parseOrigin(address)
        let key = invitation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PackError.invalid(String(localized: "请检查发布邀请码。"))
        }
        try secrets.write(key.isEmpty ? nil : Data(key.utf8), account: "publisher:" + url.absoluteString)
        defaults.set(url.absoluteString, forKey: Self.enabledKey)
        origin = url
    }

    func disable() throws {
        guard let url = origin, !busy else { return }
        defaults.removeObject(forKey: Self.enabledKey)
        origin = nil
        try secrets.write(nil, account: "publisher:" + url.absoluteString)
    }

    private func service() throws -> URL {
        guard let origin, !preview else {
            throw PackError.invalid(String(localized: "在线分享已关闭"))
        }
        return origin
    }

    func published() throws -> [PublishedPack] {
        let root = try service()
        guard let data = try secrets.read("links:" + root.absoluteString) else { return [] }
        let items = try JSONDecoder().decode([PublishedPack].self, from: data)
        for item in items { try validate(item, root: root) }
        return items
    }

    private func validate(_ item: PublishedPack, root: URL) throws {
        try validateCredentials(item)
        guard item.url == root.appending(path: "p/" + item.id) else { throw URLError(.badServerResponse) }
    }

    private func validateCredentials(_ item: PublishedPack) throws {
        guard item.id.range(of: #"^[A-Za-z0-9_-]{20,50}\z"#, options: .regularExpression) != nil,
              !item.token.isEmpty, item.token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw URLError(.badServerResponse)
        }
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil, token: String? = nil) async throws -> Data {
        let root = try service()
        var request = URLRequest(url: root.appending(path: path), timeoutInterval: 25)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (status, data) = try await send(request)
        guard root == origin else { throw CancellationError() }
        if status == 401 { throw PackError.invalid(String(localized: "请检查发布邀请码。")) }
        if status == 404 && method == "DELETE" { return Data() }
        guard (200..<300).contains(status), data.count <= 2_000_000 else {
            throw PackError.invalid(String(localized: "分享服务暂时不可用，请稍后重试。"))
        }
        return data
    }

    func catalog() async throws -> [WordPack] {
        let data = try await request("api/packs")
        return try JSONDecoder().decode([WordPack].self, from: data).map { try $0.validated() }
    }

    func publish(_ pack: WordPack, visibility: PackVisibility) async throws -> PublishedPack {
        struct Body: Encodable { let pack: WordPack; let visibility: PackVisibility }
        let root = try service()
        guard !busy else { throw URLError(.cancelled) }
        guard let key = try secrets.read("publisher:" + root.absoluteString), !key.isEmpty else {
            throw PackError.invalid(String(localized: "发布需要邀请码，请在在线分享设置中重新启用并填写。"))
        }
        var links = try published()
        let body = try JSONEncoder().encode(Body(pack: pack.validated(), visibility: visibility))
        guard body.count <= 2_000_000 else {
            throw PackError.invalid(String(localized: "词集过大或内容过长，请分批分享。"))
        }
        busy = true
        defer { busy = false }
        let data = try await request("api/packs", method: "POST", body: body, token: String(decoding: key, as: UTF8.self))
        let result = try JSONDecoder().decode(PublishedPack.self, from: data)
        try validateCredentials(result)
        do {
            try validate(result, root: root)
            guard result.visibility == visibility else { throw URLError(.badServerResponse) }
            links.append(result)
            try secrets.write(JSONEncoder().encode(links), account: "links:" + root.absoluteString)
        } catch {
            // 返回的链接有误或令牌无法保存时，只向原服务尝试撤销。
            do { _ = try await request("api/packs/" + result.id, method: "DELETE", token: result.token) }
            catch { throw PackError.invalid(String(localized: "未能确认撤销，请联系分享服务管理员。")) }
            throw error
        }
        return result
    }

    func revoke(_ item: PublishedPack) async throws {
        let root = try service()
        try validate(item, root: root)
        var links = try published()
        guard !busy, links.contains(where: { $0.id == item.id && $0.token == item.token }) else { throw URLError(.cancelled) }
        busy = true
        defer { busy = false }
        _ = try await request("api/packs/" + item.id, method: "DELETE", token: item.token)
        links.removeAll { $0.id == item.id }
        try secrets.write(JSONEncoder().encode(links), account: "links:" + root.absoluteString)
    }
}
