import Foundation

/// Where a Mac stands with its licence. Shared by the app (which stores and refreshes the
/// licence) and the CLI / MCP server (which only read it), so both apply the same rules.
public enum LicenseState: Equatable, Sendable {
    case trial(daysLeft: Int)
    case trialEnded
    case licensed(maskedKey: String)
    /// The app has never been opened on this Mac, so the trial hasn't started.
    case notStarted
}

public enum LicenseRules {
    public static let trialDays = 7
    public static let offlineGraceDays = 30
    public static let revalidateAfterDays = 30

    /// A licence stays valid for `revalidateAfterDays + offlineGraceDays` after its last
    /// successful check (the app re-checks monthly), then the trial rules apply.
    public static func state(trialStart: Date?, licenseKey: String?, lastValidated: Date?, now: Date) -> LicenseState {
        if let key = licenseKey, !key.isEmpty {
            let last = lastValidated ?? now
            let offlineDays = now.timeIntervalSince(last) / 86_400
            if offlineDays <= Double(revalidateAfterDays + offlineGraceDays) {
                return .licensed(maskedKey: mask(key))
            }
        }
        guard let start = trialStart else { return .notStarted }
        let elapsed = now.timeIntervalSince(start) / 86_400
        let left = trialDays - Int(elapsed.rounded(.down))
        return left > 0 ? .trial(daysLeft: min(left, trialDays)) : .trialEnded
    }

    /// Free tools always work; paid tools need the trial or a licence.
    public static func canUse(_ tool: ToolDescriptor, in state: LicenseState) -> Bool {
        if tool.isFree { return true }
        switch state {
        case .trial, .licensed: return true
        case .trialEnded, .notStarted: return false
        }
    }

    /// Why a paid tool is locked, in words an AI assistant can pass on to the person.
    public static func lockedReason(_ tool: ToolDescriptor, in state: LicenseState) -> ToolFailure {
        switch state {
        case .notStarted:
            return ToolFailure("\(tool.name) needs FileCaddy's free trial or a licence.",
                               suggestion: "Open FileCaddy once to start the 7-day trial, or enter a licence key in Settings › Licence.")
        default:
            return ToolFailure("\(tool.name) is part of FileCaddy's paid tools, and the trial on this Mac has ended.",
                               suggestion: "Buy a licence at https://filecaddy.app/pricing/ and enter the key in FileCaddy › Settings › Licence. The free tools keep working.")
        }
    }

    public static func mask(_ key: String) -> String {
        let tail = key.suffix(4)
        return key.count > 4 ? "••••\(tail)" : key
    }
}
