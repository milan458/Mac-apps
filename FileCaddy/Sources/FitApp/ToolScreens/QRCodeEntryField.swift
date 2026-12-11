import FitCore
import SwiftUI

/// QR Code Maker: type a link, some text, a Wi-Fi network or a contact. Each becomes a small file
/// in a private folder and joins the list like a dropped .txt; the codes are saved to Downloads.
struct QRCodeEntryField: View {
    enum Kind: String, CaseIterable, Identifiable {
        case text = "Link or text", wifi = "Wi-Fi", contact = "Contact"
        var id: String { rawValue }
    }

    let workspace: ToolWorkspace
    @State private var kind: Kind = .text
    @State private var text = ""
    @State private var ssid = ""
    @State private var password = ""
    @State private var security = "WPA"
    @State private var hidden = false
    @State private var name = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var organisation = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Code for", selection: $kind) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .onChange(of: kind) { error = nil }

            switch kind {
            case .text:
                TextField("Link or text", text: $text, prompt: Text("Paste a link, like https://example.com, or type any text"), axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
            case .wifi:
                HStack(spacing: 8) {
                    TextField("Network name", text: $ssid, prompt: Text("Network name"))
                    TextField("Password", text: $password, prompt: Text("Password (empty if none)"))
                }
                HStack(spacing: 12) {
                    Picker("Security", selection: $security) {
                        Text("WPA, WPA2 or WPA3").tag("WPA")
                        Text("WEP").tag("WEP")
                        Text("None").tag("none")
                    }
                    .fixedSize()
                    Toggle("Hidden network", isOn: $hidden)
                }
            case .contact:
                HStack(spacing: 8) {
                    TextField("Name", text: $name, prompt: Text("Name"))
                    TextField("Phone", text: $phone, prompt: Text("Phone"))
                }
                HStack(spacing: 8) {
                    TextField("Email", text: $email, prompt: Text("Email"))
                    TextField("Organisation", text: $organisation, prompt: Text("Organisation"))
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    Text("Or drop a .txt or .csv list for many codes. Codes you type are saved to Downloads.")
                        .font(.caption).foregroundStyle(.quiet)
                }
                Spacer(minLength: 8)
                Button("Add Code", action: add)
                    .disabled(!canAdd)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
        .onAppear { if workspace.files.isEmpty { focused = true } }
    }

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canAdd: Bool {
        switch kind {
        case .text: return !trimmed(text).isEmpty
        case .wifi: return !trimmed(ssid).isEmpty
        case .contact: return !trimmed(name).isEmpty || !trimmed(phone).isEmpty || !trimmed(email).isEmpty
        }
    }

    private func add() {
        guard canAdd else { return }
        let payload: String
        let ext: String
        switch kind {
        case .text:
            payload = trimmed(text)
            ext = QRContent.typedExtension
        case .wifi:
            payload = QRContent.wifi(ssid: trimmed(ssid), password: password, security: security, hidden: hidden)
            ext = QRContent.typedExtension
        case .contact:
            payload = QRContent.contact(name: trimmed(name), phone: trimmed(phone), email: trimmed(email),
                                        organisation: trimmed(organisation))
            ext = "vcf"
        }
        guard payload.utf8.count <= QRContent.maxBytes else {
            error = "That's too long for a QR code. Put it on a web page and make a code for the link."
            return
        }
        do {
            let file = try WebLinks.makeTypedFile(named: QRContent.name(for: payload), ext: ext, contents: payload)
            workspace.add([file])
            text = ""; ssid = ""; password = ""; hidden = false
            name = ""; phone = ""; email = ""; organisation = ""
        } catch {
            self.error = "Couldn't add the code: \(error.localizedDescription)"
        }
    }
}
