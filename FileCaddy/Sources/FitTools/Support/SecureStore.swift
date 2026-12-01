import FitCore
import Foundation
import Security

// Licence and trial storage, shared by the app (reads and writes) and the CLI / MCP server
// (reads only, through `LicenseRules`).

public enum SecureKey: String, CaseIterable, Sendable {
    case trialStart, licenseKey, instanceID, lastValidated
}

public protocol SecureStore: Sendable {
    func get(_ key: SecureKey) -> String?
    func set(_ key: SecureKey, _ value: String)
    func remove(_ key: SecureKey)
}

/// Keychain storage, so the trial start survives deleting and reinstalling the app.
public struct KeychainStore: SecureStore {
    let service: String

    public init(service: String = "app.filecaddy.license") {
        self.service = service
    }

    private func query(_ key: SecureKey) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key.rawValue]
    }

    public func get(_ key: SecureKey) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func set(_ key: SecureKey, _ value: String) {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query(key)
            add[kSecValueData as String] = data
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func remove(_ key: SecureKey) {
        SecItemDelete(query(key) as CFDictionary)
    }
}

/// In-memory store for tests and previews.
public final class MemoryStore: SecureStore, @unchecked Sendable {
    private var values: [SecureKey: String] = [:]
    private let lock = NSLock()
    public init(_ initial: [SecureKey: String] = [:]) { values = initial }
    public func get(_ key: SecureKey) -> String? { lock.lock(); defer { lock.unlock() }; return values[key] }
    public func set(_ key: SecureKey, _ value: String) { lock.lock(); values[key] = value; lock.unlock() }
    public func remove(_ key: SecureKey) { lock.lock(); values[key] = nil; lock.unlock() }
}

/// Read-only licence check for the CLI and MCP server. Never writes, so it never starts a trial
/// or changes what the app stored; the app owns activation, refresh and the trial start.
public enum LicenseReader {
    public static func state(store: SecureStore = KeychainStore(), now: Date = Date()) -> LicenseState {
        let date = { (key: SecureKey) in store.get(key).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        return LicenseRules.state(trialStart: date(.trialStart), licenseKey: store.get(.licenseKey),
                                  lastValidated: date(.lastValidated), now: now)
    }
}
