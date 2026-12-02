import FitCore
import SwiftUI

/// The Settings window (⌘,): General, Themes, Files, Licence, Privacy, AI apps.
public struct SettingsView: View {
    let model: AppModel

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            ThemeSettings()
                .tabItem { Label("Themes", systemImage: "paintpalette") }
            FilesListSettings()
                .tabItem { Label("Files", systemImage: "clock") }
            LicenseSettings()
                .tabItem { Label("Licence", systemImage: "key") }
            PrivacySettings()
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            AIAppsSettings()
                .tabItem { Label("AI apps", systemImage: "sparkles") }
        }
        .environment(model)
        .tint(Theme.accent)
        .frame(width: 620)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var prefs = model.preferences
        Form {
            Section("Saving results") {
                Picker("Save results", selection: locationChoice) {
                    Text("Next to the originals").tag(0)
                    Text("In a folder I choose").tag(1)
                }
                .pickerStyle(.radioGroup)
                if case .folder(let url) = prefs.outputLocation {
                    HStack {
                        Image(systemName: "folder")
                        Text(url.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Change…") { chooseFolder() }
                    }
                }
                Text("Originals are never changed. A result that isn't smaller is never saved by the compress tools.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("When a batch finishes") {
                Toggle("Notify me with the space saved", isOn: $prefs.notifyWhenDone)
                Toggle("Show the results in Finder", isOn: $prefs.revealWhenDone)
            }
            Section("Quick launcher") {
                Toggle("Open FileCaddy's tool search with ⌃⌥Space", isOn: $prefs.launcherEnabled)
                if prefs.launcherShortcutTaken {
                    Text("Another app already uses ⌃⌥Space, so the launcher can't use it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Finder") {
                Text("Right-click files in Finder › Services › “Compress with FileCaddy”, “Convert Images with FileCaddy”, “Merge PDFs with FileCaddy” or “Open in FileCaddy”. If they're missing, turn them on in System Settings › Keyboard › Keyboard Shortcuts › Services.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
    }

    private var locationChoice: Binding<Int> {
        Binding(
            get: { model.preferences.outputLocation == .nextToOriginal ? 0 : 1 },
            set: { choice in
                if choice == 0 {
                    model.preferences.outputLocation = .nextToOriginal
                } else {
                    chooseFolder()
                }
            }
        )
    }

    private func chooseFolder() {
        if let url = OpenPanel.chooseFolder(message: "Choose where FileCaddy saves results") {
            model.preferences.outputLocation = .folder(url)
        }
    }
}

// MARK: - Files list

private struct FilesListSettings: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        @Bindable var history = model.history
        Form {
            Section {
                Toggle("Keep a list of files I've worked on", isOn: $history.isEnabled)
                Text("Names, sizes and places only, kept on this Mac. Never the files themselves. The list powers the Files page and the charts on Home.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if history.isEnabled {
                Section {
                    Picker("Forget entries after", selection: $history.retentionDays) {
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                    }
                    LabeledContent("In the list", value: history.entries.count == 1 ? "1 file" : "\(history.entries.count) files")
                    Button("Clear List…", role: .destructive) { confirmClear = true }
                        .disabled(history.entries.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
        .confirmationDialog("Clear the Files list?", isPresented: $confirmClear) {
            Button("Clear List", role: .destructive) { model.history.clear() }
        } message: {
            Text("Your files stay where they are. Only the list is cleared.")
        }
    }
}

// MARK: - Licence

private struct LicenseSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var key = ""

    var body: some View {
        let license = model.license
        Form {
            Section("Status") {
                switch license.state {
                case .licensed(let masked):
                    LabeledContent("Licensed", value: masked)
                    Button("Deactivate This Mac") {
                        Task { await license.deactivate() }
                    }
                    .disabled(license.isWorking)
                    Text("Frees this Mac's activation so you can use your key on another Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .trial(let days):
                    LabeledContent("Free trial", value: "\(days) day\(days == 1 ? "" : "s") left")
                    Text("Every tool is unlocked during the trial. Afterwards, the five free tools keep working forever.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .trialEnded:
                    LabeledContent("Trial", value: "Ended")
                    Text("The five free tools keep working. A licence unlocks everything else.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !license.isLicensed {
                Section("Activate") {
                    HStack {
                        TextField("Licence key", text: $key, prompt: Text("Paste the key from your receipt email"))
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(activate)
                        Button("Activate", action: activate)
                            .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || license.isWorking)
                        if license.isWorking { ProgressView().controlSize(.small) }
                    }
                }
                Section("Buy") {
                    ForEach(LicensePlan.allCases) { plan in
                        LabeledContent(plan.title) {
                            HStack(spacing: 10) {
                                Text("\(plan.price) once").foregroundStyle(.secondary)
                                Button("Buy…") { openURL(Links.buy(plan: plan)) }
                            }
                        }
                    }
                    Text("Pay once; every tool we add in 1.x is included. 30-day refund, no questions asked. After paying, the key is on the thank-you page and in your receipt email.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = license.lastError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
    }

    private func activate() {
        let k = key
        Task {
            await model.license.activate(key: k)
            if model.license.isLicensed { key = "" }
        }
    }
}

// MARK: - Privacy

private struct PrivacySettings: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your files never leave this Mac.").font(.title3.weight(.semibold))
                    Text("Every tool runs on-device. There's no account, no analytics and no crash reporting. These are the only times FileCaddy goes online:")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            Section {
                NetworkRow(symbol: "key", title: "Licence check",
                           detail: "When you activate, then about once a month. Sends your licence key and a random ID for this Mac. Keeps working offline for 30 days.")
                NetworkRow(symbol: "arrow.clockwise", title: "Update check",
                           detail: "Once a day. Sends the app version and macOS version, nothing else.")
                NetworkRow(symbol: "sparkles", title: "AI apps you connect",
                           detail: "Only if you connect one in Settings › AI apps. FileCaddy still runs on your Mac and uploads nothing, but the AI app sees what its tools return (file names, sizes, extracted text) and may send that to its AI service.")
                NetworkRow(symbol: "nosign", title: "Everything else",
                           detail: "Nothing. No file names, sizes, tool usage or crash logs ever leave your Mac.")
            }
            Section {
                Text("Check it yourself: a network monitor such as LuLu or Little Snitch will show only the connections above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("How FileCaddy handles your data") { openURL(Links.privacy) }
                    .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
    }
}

private struct NetworkRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 20)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}
