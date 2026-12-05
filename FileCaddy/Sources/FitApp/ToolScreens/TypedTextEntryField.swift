import FitCore
import SwiftUI

/// URL Encode & Decode and Regex Tester: type or paste the text to work on. It's saved as a small
/// text file in the private typed-links folder and joins the list like a dropped .txt, so the
/// result (also shown, ready to copy) is saved to Downloads.
struct TypedTextEntryField: View {
    let workspace: ToolWorkspace
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    private var prompt: String {
        switch workspace.id {
        case "url-encode": return "Paste a link or text, like https://example.com/a%20page?q=red+shoes"
        case "regex-tester": return "Type or paste the sample text to test the pattern on"
        default: return "Type or paste text"
        }
    }

    private var hint: String {
        workspace.id == "regex-tester"
            ? "Or drop text files. Each one gets its own report."
            : "Or drop .txt files or links. Results are saved to Downloads, and shown ready to copy."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Text", text: $text, prompt: Text(prompt), axis: .vertical)
                .lineLimit(2...8)
                .font(.system(.body, design: .monospaced))
                .focused($focused)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    Text(hint).font(.caption).foregroundStyle(.quiet)
                }
                Spacer(minLength: 8)
                Button("Add Text", action: add)
                    .disabled(text.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
        .onAppear { if workspace.files.isEmpty { focused = true } }
    }

    private func add() {
        guard !text.isEmpty else { return }
        // A plain name: the text itself may be a long link full of characters a file name can't have.
        let name = workspace.id == "regex-tester" ? "Sample text" : (WebLinks.looksLikeAddress(text) ? "Link" : "Text")
        do {
            let file = try WebLinks.makeTypedFile(named: name, ext: "txt", contents: text)
            workspace.add([file])
            text = ""
            error = nil
        } catch {
            self.error = "Couldn't add the text: \(error.localizedDescription)"
        }
    }
}
