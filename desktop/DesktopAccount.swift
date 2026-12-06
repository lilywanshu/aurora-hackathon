import Foundation
import Security

enum DesktopAccount {
    struct Pairing: Decodable {
        let id: String
        let key: String
        let code: String
        let expiresIn: Int
    }

    enum ConnectionError: Error {
        case unavailable
        case keychain
    }

    private final class RejectRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let site = URL(string: "https://zengwanshu.com/aurora-s3/")!
    private static let session = URLSession(configuration: .ephemeral, delegate: RejectRedirect(), delegateQueue: nil)
    private static let keychainItem: [String: String] = [
        kSecClass as String: kSecClassGenericPassword as String,
        kSecAttrService as String: "com.aurora.buddy.chat",
        kSecAttrAccount as String: "contest-desktop-link",
    ]

    static func page(_ fragment: String) -> URL {
        var components = URLComponents(url: site, resolvingAgainstBaseURL: false)!
        components.fragment = fragment
        return components.url!
    }

    static func savedKey() -> String? {
        var query: [String: Any] = keychainItem
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let value = result as? Data else { return nil }
        return String(data: value, encoding: .utf8)
    }

    static func saveKey(_ key: String) throws {
        let value = Data(key.utf8)
        let updated = SecItemUpdate(keychainItem as CFDictionary, [kSecValueData as String: value] as CFDictionary)
        if updated == errSecSuccess { return }
        guard updated == errSecItemNotFound else { throw ConnectionError.keychain }
        var item: [String: Any] = keychainItem
        item[kSecValueData as String] = value
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ConnectionError.keychain }
    }

    static func clearKey() {
        SecItemDelete(keychainItem as CFDictionary)
    }

    private static func call(path: String, method: String, key: String? = nil, body: Data? = nil) async throws -> (Data, Int) {
        var request = URLRequest(url: site.appending(path: path), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: path == "api/desktop/chat" ? 32 : 8)
        request.httpMethod = method
        if let key { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ConnectionError.unavailable }
        return (data, http.statusCode)
    }

    static func start() async throws -> Pairing {
        let (data, status) = try await call(path: "api/desktop/link", method: "POST")
        guard status == 201 else { throw ConnectionError.unavailable }
        return try JSONDecoder().decode(Pairing.self, from: data)
    }

    static func isLinked(_ key: String) async throws -> Bool {
        let (_, status) = try await call(path: "api/desktop/link", method: "GET", key: key)
        if status == 401 { return false }
        guard status == 200 else { throw ConnectionError.unavailable }
        return true
    }

    static func unlink(_ key: String) async throws {
        let (_, status) = try await call(path: "api/desktop/link", method: "DELETE", key: key)
        guard status == 200 else { throw ConnectionError.unavailable }
    }

    static func send(_ data: Data, using key: String) async throws -> (Data, Int) {
        try await call(path: "api/desktop/chat", method: "POST", key: key, body: data)
    }
}
