import Foundation

/// Where a Mac stands with its licence. Shared by the app (which stores and refreshes the
/// licence) and the CLI / MCP server (which only read it), so both apply the same rules.
/// There is no trial and no free tier: every tool needs a licence. Refunds cover trying it.
public enum LicenseState: Equatable, Sendable {
    case unlicensed
    case licensed(maskedKey: String)
}

public enum LicenseRules {
    public static let offlineGraceDays = 30
    public static let revalidateAfterDays = 30
    public static let refundDays = 3

    /// A licence stays valid for `revalidateAfterDays + offlineGraceDays` after its last
    /// successful check (the app re-checks monthly); after that the Mac counts as unlicensed
    /// until a check succeeds again.
    public static func state(licenseKey: String?, lastValidated: Date?, now: Date) -> LicenseState {
        if let key = licenseKey, !key.isEmpty {
            let last = lastValidated ?? now
            let offlineDays = now.timeIntervalSince(last) / 86_400
            if offlineDays <= Double(revalidateAfterDays + offlineGraceDays) {
                return .licensed(maskedKey: mask(key))
            }
        }
        return .unlicensed
    }

    /// Every tool needs a licence.
    public static func canUse(_ tool: ToolDescriptor, in state: LicenseState) -> Bool {
        if case .licensed = state { return true }
        return false
    }

    /// Why a tool is locked, in words an AI assistant can pass on to the person.
    public static func lockedReason(_ tool: ToolDescriptor, in state: LicenseState) -> ToolFailure {
        ToolFailure("\(tool.name) needs a FileCaddy licence, and FileCaddy isn't activated on this Mac.",
                    suggestion: "Buy a licence at https://filecaddy.app/pricing/ and enter the key in FileCaddy › Settings › Licence.")
    }

    public static func mask(_ key: String) -> String {
        let tail = key.suffix(4)
        return key.count > 4 ? "••••\(tail)" : key
    }
}
