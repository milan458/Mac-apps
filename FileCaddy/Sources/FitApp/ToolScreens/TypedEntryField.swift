import FitCore
import SwiftUI

/// Tools that make something from what's typed (Barcode Maker, UUID Generator) or work on pasted
/// text (Word & Character Counter, Base64 Encode & Decode). As in QR Code Maker, what's typed
/// becomes a small file in a private folder and joins the list like a dropped file, so the CLI and
/// AI apps run the same way; anything saved from typed text goes to Downloads.
struct TypedEntryField: View {
    struct Copy {
        /// The text field's prompt; nil shows just the button.
        let placeholder: String?
        let button: String
        let caption: String
        let ext: String
        let multiline: Bool
        /// The file's name, from what was typed.
        let name: (String) -> String
    }

    static func copy(for toolID: String) -> Copy? {
        switch toolID {
        case "barcode-maker":
            return Copy(placeholder: "Type the code, like 4006381333931 or SHIP-0042", button: "Add Code",
                        caption: "Or drop a .txt or .csv list for many barcodes. Barcodes you type are saved to Downloads.",
                        ext: Barcode.typedExtension, multiline: false, name: { QRContent.name(for: $0) })
        case "uuid-generator":
            return Copy(placeholder: nil, button: "Make UUIDs",
                        caption: "How many, which version and the style are in the settings. Or drop a .txt or .csv list to give each line one. Saved to Downloads.",
                        ext: UUIDMaker.typedExtension, multiline: false, name: { _ in "UUIDs" })
        case "base64":
            return Copy(placeholder: "Paste Base64 to decode, or text to encode", button: "Add Text",
                        caption: "Or drop any file to encode it, or a .b64 file to decode it. Results of pasted text are saved to Downloads.",
                        ext: Base64Coding.typedExtension, multiline: true, name: { _ in "Pasted text" })
        case "word-counter":
            return Copy(placeholder: "Paste text to count its words and characters", button: "Add Text",
                        caption: "Or drop Word files, PDFs, web pages and text files.",
                        ext: "txt", multiline: true, name: { _ in "Pasted text" })
        default:
            return nil
        }
    }

    let workspace: ToolWorkspace
    let copy: Copy
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let placeholder = copy.placeholder {
                TextField("Text", text: $text, prompt: Text(placeholder), axis: .vertical)
                    .lineLimit(copy.multiline ? 3...8 : 1...3)
                    .focused($focused)
                    .onChange(of: text) { error = nil }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else {
                    Text(copy.caption).font(.caption).foregroundStyle(.quiet)
                }
                Spacer(minLength: 8)
                Button(copy.button, action: add)
                    .disabled(!canAdd)
                    .keyboardShortcut(copy.multiline ? nil : .defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
        .onAppear { if workspace.files.isEmpty && copy.placeholder != nil { focused = true } }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canAdd: Bool { copy.placeholder == nil || !trimmed.isEmpty }

    private func add() {
        guard canAdd else { return }
        // Pasted text keeps its own spacing; a typed code doesn't need stray spaces.
        let contents = copy.multiline ? text : trimmed
        do {
            let file = try WebLinks.makeTypedFile(named: copy.name(trimmed), ext: copy.ext, contents: contents)
            workspace.add([file])
            text = ""
        } catch {
            self.error = "Couldn't add it: \(error.localizedDescription)"
        }
    }
}
