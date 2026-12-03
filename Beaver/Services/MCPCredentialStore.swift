#if os(macOS)
import Foundation
import Security

/// Stores an MCP bearer credential in a Keychain access group shared by the
/// signed app and agent. The caller must provision that group in both profiles.
struct MCPCredentialStore: Sendable {
    enum CredentialError: LocalizedError, Equatable {
        case keychain(OSStatus)
        case invalidCredential

        var errorDescription: String? {
            switch self {
            case .keychain(let status):
                return SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error (\(status))"
            case .invalidCredential:
                return String(
                    localized: "mcp.credential.unavailable",
                    defaultValue:
                        "The MCP credential is unavailable. Disable and enable MCP to create a new credential.")
            }
        }
    }

    static func shared() throws -> MCPCredentialStore {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "MCPKeychainAccessGroup") as? String,
            !group.isEmpty, !group.contains("$(")
        else { throw CredentialError.invalidCredential }
        return MCPCredentialStore(accessGroup: group)
    }

    private let accessGroup: String
    private let service: String
    private let account = "bearer-token"

    init(accessGroup: String, service: String = "com.eldartutnjic.PDFHub.mcp") {
        self.accessGroup = accessGroup
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    func read() throws -> String? {
        var attributes = query
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw CredentialError.keychain(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8),
            value.utf8.count == 64,
            value.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else {
            throw CredentialError.invalidCredential
        }
        return value
    }

    /// Atomically replaces an existing item or creates it if absent.
    @discardableResult
    func rotate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let randomStatus = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard randomStatus == errSecSuccess else { throw CredentialError.keychain(randomStatus) }
        let value = bytes.map { String(format: "%02x", $0) }.joined()
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(attributes as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw CredentialError.keychain(addStatus) }
        } else if status != errSecSuccess {
            throw CredentialError.keychain(status)
        }
        return value
    }

    func revoke() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialError.keychain(status)
        }
    }
}
#endif
