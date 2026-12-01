import FitTools
import SwiftUI

/// Shown when a paid tool is run after the trial. Plain and short: what you get, one price,
/// a way to enter a key, and a real "Not Now".
struct PurchaseSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var showingKeyField = false

    var body: some View {
        let freeNames = ToolRegistry.descriptors.filter(\.isFree).map(\.name)
        VStack(alignment: .leading, spacing: 16) {
            Text("Unlock every tool").font(.title2.weight(.semibold))
            Text("Your free trial has ended. FileCaddy is $19 once for this Mac: no subscription, all 1.x updates included, and a 30-day refund if it's not for you.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Label("Compress Video and Compress PDF to any size", systemImage: "checkmark")
                Label("All PDF, image, audio and video tools", systemImage: "checkmark")
                Label("Everything runs on your Mac; nothing is uploaded", systemImage: "checkmark")
            }
            .font(.callout)
            Text("Free forever, with or without a licence: \(freeNames.joined(separator: ", ")).")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                        .buttonStyle(.link)
                }
                Spacer()
                Button("Not Now") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Buy for $19") { openURL(Links.buy) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private func activate() {
        let k = key
        Task {
            await model.license.activate(key: k)
            if model.license.isLicensed { dismiss() }
        }
    }
}
