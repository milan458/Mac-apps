import FitTools
import SwiftUI

/// Shown when a tool is run on a Mac without a licence. Plain and short: what you get, one
/// price, a way to enter a key, and a real "Not Now".
struct PurchaseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var showingKeyField = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Activate FileCaddy").font(.system(size: 24, weight: .semibold))
            Text((model.license.trialDaysLeft == nil ? "Your free trial has ended. " : "") + "FileCaddy is $19 once for this Mac: no subscription, all 1.x updates included, and a 7-day refund if it's not for you.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 9) {
                Label("Compress Video and Compress PDF to any size", systemImage: "checkmark")
                Label("All PDF, image, audio and video tools", systemImage: "checkmark")
                Label("Everything runs on your Mac; nothing is uploaded", systemImage: "checkmark")
            }
            .labelStyle(CheckLabelStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .tile(padding: 16)
            Text("Using it on more Macs? 3 Macs are $29 and 5 Macs are $39, with one key.")
                .font(.caption)
                .foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true)

            if showingKeyField {
                HStack {
                    TextField("Licence key", text: $key, prompt: Text("Paste the key from your receipt email"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(activate)
                    Button("Activate", action: activate)
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || model.license.isWorking)
                    if model.license.isWorking { ProgressView().controlSize(.small) }
                }
                if let error = model.license.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }

            HStack {
                if !showingKeyField {
                    Button("I Have a Key") { showingKeyField = true }
                        .buttonStyle(LinkButtonStyle())
                }
                Spacer()
                Button("Not Now") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Buy for $19") { openURL(Links.buy) }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 480)
        .background(GlassBackdrop(dense: true))
    }

    private func activate() {
        let k = key
        Task {
            await model.license.activate(key: k)
            if model.license.isLicensed { dismiss() }
        }
    }
}

private struct CheckLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            configuration.icon.font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.accent)
            configuration.title
        }
    }
}
