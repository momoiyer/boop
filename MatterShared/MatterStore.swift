import Foundation
import Matter
import Security

final class MatterStore: NSObject, MTRStorage {
    static let shared = MatterStore()

    private let service = "app.boop.home.matter"

    enum StoreError: LocalizedError {
        case missingAccessGroup
        case invalidValue
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .missingAccessGroup: "Boop’s shared Matter Keychain is missing from this build."
            case .invalidValue: "Boop couldn’t read the saved Matter value."
            case .keychain(let status): "Boop couldn’t access the shared Matter Keychain (\(status))."
            }
        }
    }

    func read(_ key: String) throws -> Data? {
        var query = try query(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw StoreError.invalidValue }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw StoreError.keychain(status)
        }
    }

    func insert(_ data: Data, for key: String) throws -> Bool {
        var attributes = try query(for: key)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem { return false }
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
        return true
    }

    func write(_ data: Data, for key: String) throws {
        if try insert(data, for: key) { return }

        let query = try query(for: key)
        let replacement = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, replacement as CFDictionary)
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
    }

    func remove(_ key: String) throws {
        let query = try query(for: key)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StoreError.keychain(status) }
    }

    func storageData(forKey key: String) -> Data? {
        try? read("framework.\(key)")
    }

    func setStorageData(_ value: Data, forKey key: String) -> Bool {
        do {
            try write(value, for: "framework.\(key)")
            return true
        } catch {
            return false
        }
    }

    func removeStorageData(forKey key: String) -> Bool {
        do {
            try remove("framework.\(key)")
            return true
        } catch {
            return false
        }
    }

    private func query(for key: String) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "BoopMatterKeychainGroup") as? String,
              !group.isEmpty, !group.contains("$") else {
            throw StoreError.missingAccessGroup
        }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}
