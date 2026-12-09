import FitCore
import Foundation
import Security

// Licence storage, shared by the app (reads and writes) and the CLI / MCP server
// (reads only, through `LicenseRules`).

public enum SecureKey: String, CaseIterable, Sendable {
    case licenseKey, instanceID, lastValidated
    /// When the free trial started on this Mac (seconds since 1970). Kept in the Keychain so
    /// reinstalling the app doesn't restart it.
    case trialStarted
}

public protocol SecureStore: Sendable {
    func get(_ key: SecureKey) -> String?
    func set(_ key: SecureKey, _ value: String)
    func remove(_ key: SecureKey)
}

/// Keychain storage, so the licence survives deleting and reinstalling the app.
///
/// macOS lets only the apps on an item's access list read it without asking for the login password.
/// The app writes each item with both itself and its embedded `filecaddy` helper (CLI and MCP server
/// for AI apps) on that list, so neither ever prompts. Entries are matched by code signature, so
/// updates signed by the same developer keep access. The helper only reads, and never prompts: an AI
/// app runs it in the background, where a password dialog would hang the request.
public struct KeychainStore: SecureStore {
    let service: String
    let allowsPrompt: Bool

    public init(service: String = "app.filecaddy.license", allowsPrompt: Bool = true) {
        self.service = service
        self.allowsPrompt = allowsPrompt
    }

    private func query(_ key: SecureKey) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key.rawValue]
    }

    public enum Lookup: Equatable { case value(String), missing, blocked }

    public func get(_ key: SecureKey) -> String? {
        if case .value(let value) = lookup(key) { return value }
        return nil
    }

    /// Like `get`, but says whether the item is there and only reading it was refused.
    public func lookup(_ key: SecureKey) -> Lookup {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status: OSStatus
        if allowsPrompt {
            status = SecItemCopyMatching(q as CFDictionary, &out)
        } else {
            // kSecUseAuthenticationUI only covers the data protection keychain. The licence is in the
            // login keychain, where a reader missing from the item's access list gets a password
            // dialog and waits for it, so an AI app's request would hang. With user interaction off,
            // that read fails at once instead.
            q[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
            status = Self.withoutUserInteraction { SecItemCopyMatching(q as CFDictionary, &out) }
        }
        switch status {
        case errSecSuccess:
            guard let data = out as? Data, let value = String(data: data, encoding: .utf8) else { return .missing }
            return .value(value)
        case errSecItemNotFound:
            return .missing
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled, errSecInteractionRequired:
            return .blocked
        default:
            return .missing
        }
    }

    private static let interactionLock = NSLock()

    private static func withoutUserInteraction(_ body: () -> OSStatus) -> OSStatus {
        interactionLock.lock()
        defer { interactionLock.unlock() }
        var previous: DarwinBoolean = true
        SecKeychainGetUserInteractionAllowed(&previous)
        SecKeychainSetUserInteractionAllowed(false)
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return body()
    }

    public func set(_ key: SecureKey, _ value: String) {
        // Replace rather than update, so an item saved by an older build gets today's access list.
        SecItemDelete(query(key) as CFDictionary)
        var add = query(key)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrLabel as String] = "FileCaddy licence"
        if let access = Self.sharedAccess() { add[kSecAttrAccess as String] = access }
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            add[kSecAttrAccess as String] = nil
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func remove(_ key: SecureKey) {
        SecItemDelete(query(key) as CFDictionary)
    }

    /// An access list naming this app and, when it's inside the app bundle, the `filecaddy` helper.
    private static func sharedAccess() -> SecAccess? {
        var apps: [SecTrustedApplication] = []
        var me: SecTrustedApplication?
        if SecTrustedApplicationCreateFromPath(nil, &me) == errSecSuccess, let me { apps.append(me) }
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/filecaddy").path
        if FileManager.default.isExecutableFile(atPath: helper) {
            var h: SecTrustedApplication?
            if SecTrustedApplicationCreateFromPath(helper, &h) == errSecSuccess, let h { apps.append(h) }
        }
        guard !apps.isEmpty else { return nil }
        var access: SecAccess?
        guard SecAccessCreate("FileCaddy licence" as CFString, apps as CFArray, &access) == errSecSuccess else { return nil }
        return access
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

/// Read-only licence check for the CLI and MCP server. Never writes, so it never changes what
/// the app stored; the app owns activation and refresh.
public enum LicenseReader {
    public static func state(store: SecureStore = KeychainStore(allowsPrompt: false), now: Date = Date()) -> LicenseState {
        if let keychain = store as? KeychainStore, keychain.lookup(.licenseKey) == .blocked { return .unreadable }
        let date = { (key: SecureKey) in store.get(key).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        return LicenseRules.state(licenseKey: store.get(.licenseKey), lastValidated: date(.lastValidated),
                                  trialStarted: date(.trialStarted), now: now)
    }
}
