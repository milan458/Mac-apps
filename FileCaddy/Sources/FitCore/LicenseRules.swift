import Foundation

/// Where a Mac stands with its licence. Shared by the app (which stores and refreshes the
/// licence) and the CLI / MCP server (which only read it), so both apply the same rules.
/// A new Mac gets a free trial of every tool for `LicenseRules.trialDays` days (no card, no
/// account), counted from the app's first launch; after that every tool needs a licence.
public enum LicenseState: Equatable, Sendable {
    case unlicensed
    case licensed(maskedKey: String)
    /// The free trial is running: every tool works, with `daysLeft` days to go (1 on the last day).
    case trial(daysLeft: Int)
    /// Only the CLI / MCP server: the licence is in the Keychain, but this copy of the helper
    /// isn't allowed to read it without a password prompt (the app hasn't shared it since the
    /// licence was last saved, e.g. by a different build). Opening the app fixes it.
    case unreadable
}

public enum LicenseRules {
    public static let offlineGraceDays = 30
    public static let revalidateAfterDays = 30
    public static let refundDays = 7
    /// Length of the free trial, counted from the app's first launch on this Mac. 0 turns the
    /// trial off (every tool then needs a licence from the start).
    public static let trialDays = 7

    /// A licence stays valid for `revalidateAfterDays + offlineGraceDays` after its last
    /// successful check (the app re-checks monthly); after that the Mac counts as unlicensed
    /// until a check succeeds again.
    ///
    /// Without a working licence, a Mac whose trial started less than `trialDays` ago is in the
    /// trial. A start date in the future (the clock was set back) doesn't extend it.
    public static func state(licenseKey: String?, lastValidated: Date?, trialStarted: Date? = nil,
                             now: Date, trialDays: Int = LicenseRules.trialDays) -> LicenseState {
        if let key = licenseKey, !key.isEmpty {
            let last = lastValidated ?? now
            let offlineDays = now.timeIntervalSince(last) / 86_400
            if offlineDays <= Double(revalidateAfterDays + offlineGraceDays) {
                return .licensed(maskedKey: mask(key))
            }
        }
        if trialDays > 0, let started = trialStarted, started <= now.addingTimeInterval(86_400) {
            let elapsed = max(0, now.timeIntervalSince(started)) / 86_400
            if elapsed < Double(trialDays) {
                return .trial(daysLeft: max(1, Int((Double(trialDays) - elapsed).rounded(.up))))
            }
        }
        return .unlicensed
    }

    /// Every tool works with a licence or during the free trial.
    public static func canUse(_ tool: ToolDescriptor, in state: LicenseState) -> Bool {
        switch state {
        case .licensed, .trial: return true
        case .unlicensed, .unreadable: return false
        }
    }

    /// Why a tool is locked, in words an AI assistant can pass on to the person.
    public static func lockedReason(_ tool: ToolDescriptor, in state: LicenseState) -> ToolFailure {
        if state == .unreadable {
            return ToolFailure("\(tool.name) didn't run: FileCaddy couldn't read its licence from the Keychain without asking for your password.",
                               suggestion: "Open the FileCaddy app once (it lets AI apps read the licence), then try again.")
        }
        return ToolFailure("\(tool.name) needs a FileCaddy licence: the free trial has ended and FileCaddy isn't activated on this Mac.",
                           suggestion: "Buy a licence at https://filecaddy.app/pricing/ and enter the key in FileCaddy › Settings › Licence.")
    }

    public static func mask(_ key: String) -> String {
        let tail = key.suffix(4)
        return key.count > 4 ? "••••\(tail)" : key
    }
}
