import SwiftUI

/// Shown once on first launch: what the app does, the promise, and the shortcut. No sign-up.
struct WelcomeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Image("app-logo", bundle: .module).resizable().interpolation(.high).frame(width: 64, height: 64).padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text("Welcome to FileCaddy")
                    .font(.system(size: 30, weight: .semibold))
                Text(licenceLine)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StageLight())
            VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 16) {
                row("tray.and.arrow.down", "Drop files anywhere",
                    "On the window, the Dock icon, or a “Make it fit” limit. FileCaddy suggests the right tool.")
                row("paperplane", "Pick where it's going",
                    "Discord, email, WhatsApp or a size you type. No codecs to learn.")
                row("checkmark.shield", "Your originals are safe",
                    "Results are saved next to them. Nothing bigger is ever saved, and nothing is uploaded.")
                row("command", "⌃⌥Space from anywhere",
                    "Opens tool search over any app. You can turn it off in Settings.")
            }
            HStack {
                Button("Get Started") {
                    model.preferences.hasSeenWelcome = true
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PrimaryButtonStyle(large: true))
            }
            }
            .padding(28)
        }
        .frame(width: 520)
        .background(GlassBackdrop(dense: true))
    }

    private var licenceLine: String {
        switch model.license.state {
        case .licensed: return "Thanks for buying FileCaddy."
        case .trial(let days): return "Every tool is free to use for \(days) day\(days == 1 ? "" : "s"), no card needed. After that FileCaddy is $19 once for this Mac."
        case .unlicensed, .unreadable: return "FileCaddy is $19 once for this Mac, with a 7-day refund. Already bought it? Enter your key in Settings › Licence."
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .background(Theme.mint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
