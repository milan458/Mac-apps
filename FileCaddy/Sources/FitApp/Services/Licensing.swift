import FitCore
import FitTools
import Foundation
import Observation
import Security

/// Licence state for the direct-download build (sold through Dodo Payments).
///
/// Rules: a free 7-day trial of every tool from the first launch (no card), then every tool
/// needs a licence (plus a 7-day refund); a key activates on 1–5 Macs depending on the plan; checks again about monthly and keeps
/// working offline for 30 days; users can move a licence to a new Mac themselves.
@MainActor
@Observable
public final class LicenseManager {
    public typealias State = LicenseState

    public static let trialDays = LicenseRules.trialDays
    public static let offlineGraceDays = LicenseRules.offlineGraceDays
    public static let revalidateAfterDays = LicenseRules.revalidateAfterDays

    public private(set) var state: State = .unlicensed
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
        // Save the items again whenever this build changes, so their access list names this app and
        // its `filecaddy` helper and AI apps can read the licence without a keychain prompt. Once
        // isn't enough: another build (a test build, say) may have saved them since, with its own
        // signature on the list.
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        if store is KeychainStore, UserDefaults.standard.string(forKey: "LicenseKeychainSharedBuild") != build {
            for key in SecureKey.allCases { if let value = store.get(key) { store.set(key, value) } }
            UserDefaults.standard.set(build, forKey: "LicenseKeychainSharedBuild")
        }
        // The free trial starts on the first launch. Never restarted: the date stays in the
        // Keychain across reinstalls, and a Mac that has ever been activated doesn't get one.
        if Self.trialDays > 0, store.get(.trialStarted) == nil, store.get(.licenseKey) == nil {
            store.set(.trialStarted, String(now().timeIntervalSince1970))
        }
        recompute()
    }

    /// Every tool works with a licence or during the free trial.
    public func canUse(_ tool: ToolDescriptor) -> Bool { LicenseRules.canUse(tool, in: state) }

    public var isLicensed: Bool { if case .licensed = state { return true }; return false }

    /// Days left in the free trial, or nil when it isn't running.
    public var trialDaysLeft: Int? { if case .trial(let days) = state { return days }; return nil }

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

    /// Same rules as the CLI and MCP server (LicenseRules).
    func recompute() {
        let date = { (key: SecureKey) in self.store.get(key).flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        state = LicenseRules.state(licenseKey: store.get(.licenseKey), lastValidated: date(.lastValidated),
                                   trialStarted: date(.trialStarted), now: now())
    }

    static func mask(_ key: String) -> String { LicenseRules.mask(key) }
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

    /// Release builds use live.dodopayments.com. To try keys from Dodo's test mode, run
    /// `defaults write app.filecaddy.mac LicenseServer test` and reopen FileCaddy
    /// (`defaults delete app.filecaddy.mac LicenseServer` to go back).
    public init(baseURL: URL = DodoLicenseService.defaultBaseURL) {
        self.baseURL = baseURL
    }

    public static var defaultBaseURL: URL {
        UserDefaults.standard.string(forKey: "LicenseServer") == "test"
            ? URL(string: "https://test.dodopayments.com")!
            : URL(string: "https://live.dodopayments.com")!
    }

    public var isTestMode: Bool { baseURL.host == "test.dodopayments.com" }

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
