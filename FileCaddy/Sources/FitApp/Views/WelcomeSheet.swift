import SwiftUI

/// Shown once on first launch: what the app does, the promise, and the shortcut. No sign-up.
struct WelcomeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Welcome to FileCaddy")
                    .font(.system(size: 28, weight: .semibold))
                Text(trialLine)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 16) {
                row("tray.and.arrow.down", "Drop files anywhere",
                    "On the window, the Dock icon, or a “Fit under” card. FileCaddy suggests the right tool.")
                row("paperplane", "Pick where it's going",
                    "Discord, email, WhatsApp or a size you type. No codecs to learn.")
                row("checkmark.shield", "Your originals are safe",
                    "Results are saved next to them. Nothing bigger is ever saved, and nothing is uploaded.")
                row("command", "⌃⌥Space from anywhere",
                    "Opens tool search over any app. You can turn it off in Settings.")
            }
            HStack {
                Spacer()
                Button("Get Started") {
                    model.preferences.hasSeenWelcome = true
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(30)
        .frame(width: 520)
        .background(GlassBackdrop())
    }

    private var trialLine: String {
        switch model.license.state {
        case .trial(let days): return "Every tool is unlocked for \(days) day\(days == 1 ? "" : "s"). No card, no account."
        case .licensed: return "Thanks for buying FileCaddy."
        case .trialEnded: return "Five tools are free forever. The rest are $19, once."
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .glassCard(radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
