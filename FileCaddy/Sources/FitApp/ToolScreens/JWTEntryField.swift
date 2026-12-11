import FitCore
import FitTools
import SwiftUI

/// JWT Decoder: paste a token. It's checked, saved as a small file in a private folder and joins
/// the list like a dropped text file; the decoded report goes to Downloads.
struct JWTEntryField: View {
    let workspace: ToolWorkspace
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Token", text: $text, prompt: Text("Paste a token, like eyJhbGciOi… (Bearer is fine too)"), axis: .vertical)
                .lineLimit(1...5)
                .font(.system(.body, design: .monospaced))
                .focused($focused)
                .onChange(of: text) { error = nil }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    Text("Decoded on this Mac and never sent anywhere. Or drop text files that contain tokens.")
                        .font(.caption).foregroundStyle(.quiet)
                }
                Spacer(minLength: 8)
                Button("Add Token", action: add)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
        .onAppear { if workspace.files.isEmpty { focused = true } }
    }

    private func add() {
        let token: JWTToken
        do {
            token = try JWTToken.parse(text)
        } catch let failure as ToolFailure {
            error = failure.message
            return
        } catch {
            self.error = "That isn't a token FileCaddy can read."
            return
        }
        // Named after who the token is about, so the report is easy to find.
        let claims = token.claims
        let subject = claims.first(where: { $0.key == "sub" })?.value ?? claims.first(where: { $0.key == "email" })?.value
        let name = subject.map { "Token \($0.prefix(40))" } ?? "Token"
        do {
            let file = try WebLinks.makeTypedFile(named: name, ext: JWTDecoderTool.typedExtension, contents: JWTToken.clean(text))
            workspace.add([file])
            text = ""
        } catch {
            self.error = "Couldn't add the token: \(error.localizedDescription)"
        }
    }
}
