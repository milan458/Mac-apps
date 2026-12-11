import AppKit
import FitCore
import FitTools
import SwiftUI

// Next 50, week 2: input fields for tools that don't need a file. Like QR Code Maker's field, each
// turns what's typed (or picked) into a small file in a private folder that joins the list; its
// results are saved to Downloads.

/// Colour Picker & Palette: pick a colour anywhere on screen with the system's colour sampler (the
/// magnifying loupe; no permission needed), or type one.
struct ColourEntryField: View {
    let workspace: ToolWorkspace
    @State private var text = ""
    @State private var error: String?
    /// Kept while the loupe is showing.
    @State private var sampler: NSColorSampler?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(action: pick) {
                    Label("Pick on Screen", systemImage: "eyedropper")
                }
                .help("Shows a magnifier: click any pixel on screen to get its colour.")
                TextField("Colour", text: $text, prompt: Text("Or type a colour: #1E90FF, rgb(30, 144, 255)…"))
                    .onSubmit(add)
                Button("Add", action: add)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("Drop images to get their palette. A picked or typed colour is shown in hex, RGB, HSL, CMYK and SwiftUI, ready to copy.")
                    .font(.caption).foregroundStyle(.quiet)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
    }

    private func pick() {
        let picker = NSColorSampler()
        sampler = picker
        picker.show { color in
            let picked: RGBColour? = color?.usingColorSpace(.sRGB).map { srgb in
                RGBColour(r: Int((srgb.redComponent * 255).rounded()), g: Int((srgb.greenComponent * 255).rounded()),
                          b: Int((srgb.blueComponent * 255).rounded()))
            }
            Task { @MainActor in
                sampler = nil
                if let picked { addColour(picked) }
            }
        }
    }

    private func add() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        guard let colour = RGBColour(parsing: typed) else {
            error = "“\(typed)” isn't a colour. Try #1E90FF, rgb(30, 144, 255) or hsl(210, 100%, 56%)."
            return
        }
        addColour(colour)
        text = ""
    }

    private func addColour(_ colour: RGBColour) {
        do {
            let file = try WebLinks.makeTypedFile(named: "Colour \(colour.hex.dropFirst())", ext: ColourPickerTool.typedExtension,
                                                  contents: colour.hex)
            workspace.add([file])
            error = nil
        } catch {
            self.error = "Couldn't add the colour: \(error.localizedDescription)"
        }
    }
}

/// Lorem Ipsum & Placeholders: nothing to drop, so a button makes a request (with any image sizes
/// typed here); the text comes from the settings.
struct PlaceholderEntryField: View {
    let workspace: ToolWorkspace
    @State private var sizes = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Image sizes", text: $sizes, prompt: Text("Image sizes, if you want pictures: 1200x630, 300x250"))
                    .onSubmit(add)
                Button("Add Placeholders", action: add)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("The text (how many paragraphs, Word or plain) is set on the right. Results are saved to Downloads.")
                    .font(.caption).foregroundStyle(.quiet)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
    }

    private func add() {
        let typed = sizes.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try PlaceholderSizes.parse(typed)
            let file = try WebLinks.makeTypedFile(named: "Placeholders", ext: PlaceholderMakerTool.typedExtension, contents: typed)
            workspace.add([file])
            sizes = ""
            error = nil
        } catch let failure as ToolFailure {
            error = failure.description
        } catch {
            self.error = "Couldn't add it: \(error.localizedDescription)"
        }
    }
}

/// Timestamp Converter: type or paste timestamps or dates (one per line), or take the time now.
struct TimestampEntryField: View {
    let workspace: ToolWorkspace
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                TextField("Timestamp", text: $text, prompt: Text("A timestamp or a date: 1767225600, 2026-12-04 14:30…"), axis: .vertical)
                    .lineLimit(1...5)
                Button("Now") { text = String(Int(Date().timeIntervalSince1970)) }
                    .help("The current Unix time, in seconds.")
                Button("Add", action: add)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("One per line for several. Or drop a .txt list, or a CSV to add a converted column. Typed ones are saved to Downloads.")
                    .font(.caption).foregroundStyle(.quiet)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .pane()
    }

    private func add() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        let first = typed.components(separatedBy: .newlines).first ?? typed
        do {
            let file = try WebLinks.makeTypedFile(named: "Timestamp \(first.prefix(40))", ext: TimestampConverterTool.typedExtension,
                                                  contents: typed)
            workspace.add([file])
            text = ""
            error = nil
        } catch {
            self.error = "Couldn't add it: \(error.localizedDescription)"
        }
    }
}
