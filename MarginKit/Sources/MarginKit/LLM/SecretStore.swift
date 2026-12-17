import Foundation
import Security

/// Where a secret, such as the Anthropic API key, is kept.
public protocol SecretStore: Sendable {
    func read() -> String?
    func write(_ value: String) throws
    func delete() throws
}

/// A generic password in the login keychain.
public struct KeychainSecretStore: SecretStore {
    public let service: String
    public let account: String
    public let label: String

    public init(service: String, account: String, label: String) {
        self.service = service
        self.account = account
        self.label = label
    }

    /// Where Margin keeps the Anthropic API key.
    public static let anthropicAPIKey = KeychainSecretStore(
        service: "com.hkozloff4.margin",
        account: "anthropic-api-key",
        label: "Margin: Anthropic API key")

    public struct Failure: Error, Equatable {
        public let status: OSStatus
        public var message: String {
            (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error \(status)"
        }
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read() -> String? {
        var query = self.query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ value: String) throws {
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: label]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(update) { _, new in new }
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure(status: added) }
        } else if status != errSecSuccess {
            throw Failure(status: status)
        }
    }

    public func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}

/// A secret held in memory, for tests and previews.
public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    public init(_ value: String? = nil) {
        self.value = value
    }

    public func read() -> String? {
        lock.withLock { value }
    }

    public func write(_ value: String) throws {
        lock.withLock { self.value = value }
    }

    public func delete() throws {
        lock.withLock { value = nil }
    }
}
