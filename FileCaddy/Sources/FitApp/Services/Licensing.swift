import FitCore
import Foundation
import Observation
import Security

/// Licence and trial state for the direct-download build (sold through Dodo Payments).
///
/// Rules (from the plan): 7-day full trial with no card, then the free tools keep working
/// forever; a key activates on 1–5 Macs depending on the plan; checks again about monthly
/// and keeps working offline for 30 days; users can move a licence to a new Mac themselves.
@MainActor
@Observable
public final class LicenseManager {
    public enum State: Equatable {
        case trial(daysLeft: Int)
        case trialEnded
        case licensed(maskedKey: String)
    }

    public static let trialDays = 7
    public static let offlineGraceDays = 30
    public static let revalidateAfterDays = 30

    public private(set) var state: State = .trialEnded
    public private(set) var isWorking = false
    public private(set) var lastError: String?

    private let service: LicenseService
    private let store: SecureStore
    private let now: () -> Date

    public init(service: LicenseService = DodoLicenseService(), store: SecureStore = KeychainStore(),
                now: @escaping () -> Date = Date.init) {
        self.service = service
        self.store = store
        self.now = now
        if store.get(.trialStart) == nil {
            store.set(.trialStart, String(now().timeIntervalSince1970))
        }
        recompute()
    }

    /// Free tools always work; paid tools need the trial or a licence.
    public func canUse(_ tool: ToolDescriptor) -> Bool {
        if tool.isFree { return true }
        switch state {
        case .trial, .licensed: return true
        case .trialEnded: return false
        }
    }

    public var isLicensed: Bool { if case .licensed = state { return true }; return false }

    // MARK: Activation

    public func activate(key rawKey: String) async {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { lastError = "Paste the licence key from your receipt email."; return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            let instance = try await service.activate(key: key, deviceName: Host.current().localizedName ?? "Mac")
            store.set(.licenseKey, key)
            store.set(.instanceID, instance)
            store.set(.lastValidated, String(now().timeIntervalSince1970))
            recompute()
        } catch {
            lastError = (error as? ToolFailure)?.description ?? error.localizedDescription
        }
    }

    /// Frees this Mac's activation so the key can be used on another Mac.
    public func deactivate() async {
        guard let key = store.get(.licenseKey), let instance = store.get(.instanceID) else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            try await service.deactivate(key: key, instanceID: instance)
        } catch {
            // Still remove it locally; the activation can be freed from the receipt email too.
            lastError = "This Mac is deactivated, but the server couldn't be reached to free the activation. It will be freed automatically, or contact support."
        }
        store.remove(.licenseKey)
        store.remove(.instanceID)
        store.remove(.lastValidated)
        recompute()
    }

    /// Called at launch and about daily: re-checks the licence monthly, tolerating 30 days offline.
    public func refreshIfNeeded() async {
        guard let key = store.get(.licenseKey) else { recompute(); return }
        let last = store.get(.lastValidated).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? .distantPast
        guard now().timeIntervalSince(last) > Double(Self.revalidateAfterDays) * 86_400 else { recompute(); return }
        do {
            let valid = try await service.validate(key: key, instanceID: store.get(.instanceID))
            if valid {
                store.set(.lastValidated, String(now().timeIntervalSince1970))
            } else {
                store.remove(.licenseKey)
                store.remove(.instanceID)
                lastError = "Your licence is no longer active on this Mac. If you think this is a mistake, contact support with your receipt."
            }
        } catch {
            // Offline or server down: keep working within the grace period.
        }
        recompute()
    }

    // MARK: State

    func recompute() {
        if let key = store.get(.licenseKey) {
            let last = store.get(.lastValidated).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? now()
            let offlineDays = now().timeIntervalSince(last) / 86_400
            if offlineDays <= Double(Self.revalidateAfterDays + Self.offlineGraceDays) {
                state = .licensed(maskedKey: Self.mask(key))
                return
            }
        }
        let start = store.get(.trialStart).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? now()
        let elapsed = now().timeIntervalSince(start) / 86_400
        let left = Self.trialDays - Int(elapsed.rounded(.down))
        state = left > 0 ? .trial(daysLeft: min(left, Self.trialDays)) : .trialEnded
    }

    static func mask(_ key: String) -> String {
        let tail = key.suffix(4)
        return key.count > 4 ? "••••\(tail)" : key
    }
}

// MARK: - Licence server

public protocol LicenseService: Sendable {
    /// Returns the activation (instance) id, which is needed to deactivate later.
    func activate(key: String, deviceName: String) async throws -> String
    func validate(key: String, instanceID: String?) async throws -> Bool
    func deactivate(key: String, instanceID: String) async throws
}

/// Dodo Payments' public licence endpoints (no API key needed):
/// POST /licenses/activate, /licenses/validate, /licenses/deactivate.
public struct DodoLicenseService: LicenseService {
    public let baseURL: URL

    /// Test keys go to test.dodopayments.com; release builds use live.
    public init(baseURL: URL = URL(string: "https://live.dodopayments.com")!) {
        self.baseURL = baseURL
    }

    public func activate(key: String, deviceName: String) async throws -> String {
        let (data, status) = try await post("licenses/activate", ["license_key": key, "name": deviceName])
        switch status {
        case 200..<300:
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let id = obj["id"] as? String else {
                throw ToolFailure("The licence server sent an unexpected reply.", suggestion: "Try again in a minute.")
            }
            return id
        case 403: throw ToolFailure("This licence key isn't active.", suggestion: "Check your receipt email, or contact support.")
        case 404: throw ToolFailure("That licence key wasn't found.", suggestion: "Copy it again from your receipt email.")
        case 422: throw ToolFailure("This key is already active on its maximum number of Macs.",
                                    suggestion: "Deactivate it on a Mac you no longer use (Settings › Licence), or upgrade to a 3- or 5-Mac licence.")
        default: throw ToolFailure("The licence server returned an error (\(status)).", suggestion: "Try again in a minute.")
        }
    }

    public func validate(key: String, instanceID: String?) async throws -> Bool {
        var body = ["license_key": key]
        if let instanceID { body["license_key_instance_id"] = instanceID }
        let (data, status) = try await post("licenses/validate", body)
        guard (200..<300).contains(status) else {
            if status == 404 || status == 403 { return false }
            throw ToolFailure("Licence check failed (\(status)).")
        }
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return obj?["valid"] as? Bool ?? false
    }

    public func deactivate(key: String, instanceID: String) async throws {
        let (_, status) = try await post("licenses/deactivate", ["license_key": key, "license_key_instance_id": instanceID])
        guard (200..<300).contains(status) else { throw ToolFailure("Deactivation failed (\(status)).") }
    }

    private func post(_ path: String, _ body: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw ToolFailure("Couldn't reach the licence server.", suggestion: "Check your internet connection and try again.")
        }
    }
}

// MARK: - Storage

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
