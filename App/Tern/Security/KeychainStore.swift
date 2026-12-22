import Foundation
import LocalAuthentication
import Security

/// Generic passwords in the Keychain of this app. There is no access group, so no other app can read them, and the
/// items never go to iCloud or to another device.
final class KeychainStore: SecretStore {
    private let servicePrefix: String

    init(servicePrefix: String = Bundle.main.bundleIdentifier ?? "tern") {
        self.servicePrefix = servicePrefix
    }

    func save(_ data: Data, kind: SecretKind, account: String) throws(KeychainError) {
        // An update of an item with user presence asks for Face ID. Delete and add does not.
        try delete(kind, account: account)
        var attributes = baseQuery(kind, account: account)
        attributes[kSecValueData] = data
        if kind.needsUserPresence {
            attributes[kSecAttrAccessControl] = try DeviceAccess.secret()
        } else {
            attributes[kSecAttrAccessible] = DeviceAccess.accessibility
        }
        try check(SecItemAdd(attributes as CFDictionary, nil))
    }

    func read(_ kind: SecretKind, account: String, context: LAContext) throws(KeychainError) -> Data? {
        var query = baseQuery(kind, account: account)
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecReturnData] = true
        query[kSecUseAuthenticationContext] = context
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw .unexpectedData }
        return data
    }

    func contains(_ kind: SecretKind, account: String) throws(KeychainError) -> Bool {
        var query = baseQuery(kind, account: account)
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecUseAuthenticationContext] = silentContext()
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        switch status {
        // "Interaction not allowed" means that the item is there and needs Face ID.
        case errSecSuccess, errSecInteractionNotAllowed: return true
        case errSecItemNotFound: return false
        default: throw .status(status)
        }
    }

    func accounts(of kind: SecretKind) throws(KeychainError) -> [String] {
        var query = baseQuery(kind)
        query[kSecMatchLimit] = kSecMatchLimitAll
        query[kSecReturnAttributes] = true
        query[kSecUseAuthenticationContext] = silentContext()
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let items = result as? [[String: Any]] else { throw .unexpectedData }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    func delete(_ kind: SecretKind, account: String) throws(KeychainError) {
        try delete(baseQuery(kind, account: account))
    }

    func deleteAll() throws(KeychainError) {
        for kind in SecretKind.allCases { try delete(baseQuery(kind)) }
    }

    private func delete(_ query: [CFString: Any]) throws(KeychainError) {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func baseQuery(_ kind: SecretKind, account: String? = nil) -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "\(servicePrefix).\(kind.rawValue)",
            // Write "not in iCloud" explicitly, and not as a default that someone could miss.
            kSecAttrSynchronizable: false,
            kSecUseDataProtectionKeychain: true,
        ]
        if let account { query[kSecAttrAccount] = account }
        return query
    }

    /// With this context the Keychain gives an error where it would show a dialog.
    private func silentContext() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    private func check(_ status: OSStatus) throws(KeychainError) {
        switch status {
        case errSecSuccess: return
        case errSecInteractionNotAllowed: throw .deviceLocked
        case errSecUserCanceled: throw .cancelled
        default: throw .status(status)
        }
    }
}

/// The one place that sets how strict the Keychain and the Secure Enclave are.
enum DeviceAccess {
    #if targetEnvironment(simulator)
    // The simulator has no passcode, so the strict class cannot store anything there. This is a compile-time
    // condition. A build for a real iPhone does not contain this path.
    static let accessibility = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    private static let userPresence: SecAccessControlCreateFlags = []
    #else
    static let accessibility = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
    private static let userPresence: SecAccessControlCreateFlags = .userPresence
    #endif

    /// For passwords and keys in the Keychain.
    static func secret() throws(KeychainError) -> SecAccessControl {
        try make(userPresence)
    }

    /// For private keys in the Secure Enclave.
    static func signing() throws(KeychainError) -> SecAccessControl {
        try make([.privateKeyUsage, userPresence])
    }

    private static func make(_ flags: SecAccessControlCreateFlags) throws(KeychainError) -> SecAccessControl {
        guard let control = SecAccessControlCreateWithFlags(nil, accessibility, flags, nil) else {
            throw .status(errSecParam)
        }
        return control
    }
}
