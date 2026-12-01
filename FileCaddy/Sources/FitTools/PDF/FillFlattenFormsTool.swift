import CoreGraphics
import Foundation
import FitCore
import PDFKit

/// Fill & Flatten Forms: optionally fills form fields from "Field name = value" lines, then burns
/// the fields and comments into the pages so the answers can't shift, vanish or be edited
/// (Preview's filled forms sometimes show empty in other apps). Lists the form's fields in the
/// result text so people know which names to use. Web links are kept.
public struct FillFlattenFormsTool: FileTool {
    public struct Options: ToolOptions {
        /// Answers to fill in first, one per line or separated by semicolons:
        /// "Name = Jane Doe; Date = 1 Dec 2026; Agree = yes". Checkboxes take yes or no.
        public var values: String = ""
        /// Burn fields and comments into the pages. Off = fill only, and the form stays editable.
        public var flatten: Bool = true
        public var password: String = ""

        public init() {}

        public static var presets: [ToolPreset<FillFlattenFormsTool.Options>] {
            var fillOnly = Options(); fillOnly.flatten = false
            return [
                ToolPreset("Flatten", detail: "Lock the answers in", Options()),
                ToolPreset("Fill only", detail: "Keep the form editable", fillOnly),
            ]
        }
    }

    public let descriptor = ToolDescriptor(
        id: "fill-flatten-forms",
        name: "Fill & Flatten Forms",
        summary: "Fill in a PDF form and lock the answers into the page so they can't change.",
        categories: [.pdf],
        accepts: [.pdf],
        keywords: ["form", "fill", "flatten", "fields", "acroform", "lock answers", "fillable"],
        pickerRank: 45
    )

    public init() {}

    /// One form field as people see it (radio buttons and repeated fields share one name).
    struct Field {
        let name: String
        let kind: String
        var value: String
        var choices: [String]
    }

    public func run(_ job: ToolJob<Options>) async throws -> ToolProduct {
        let opts = job.options
        let doc = try PDFSupport.open(job.input, password: opts.password.isEmpty ? nil : opts.password)
        let count = doc.pageCount
        let answers = try Self.parseValues(opts.values)

        // Fill.
        var filled: [String] = []
        if !answers.isEmpty {
            let widgets = Self.widgets(in: doc)
            let names = Self.fields(in: doc).map(\.name)
            for (name, value) in answers {
                let matching = widgets.filter { ($0.fieldName ?? "").caseInsensitiveCompare(name) == .orderedSame }
                guard !matching.isEmpty else {
                    throw ToolFailure("This form has no field called “\(name)”.",
                                      suggestion: names.isEmpty ? "This PDF has no fillable fields." : "Its fields are: \(names.joined(separator: ", ")).")
                }
                for widget in matching { try Self.fill(widget, with: value, fieldName: name) }
                filled.append(name)
            }
        }
        let fields = Self.fields(in: doc)
        let fieldList = Self.describe(fields)
        job.progress(0.3)

        if !opts.flatten {
            guard !filled.isEmpty else {
                guard !fields.isEmpty else { throw ToolSkip("This PDF has no form fields to fill.") }
                return ToolProduct(notes: ["Listed \(fields.count) field\(fields.count == 1 ? "" : "s"). Add answers like “Name = Jane” to fill them in."],
                                   text: fieldList)
            }
            let out = job.output(for: job.input, suffix: "-filled", ext: "pdf")
            try PDFSupport.write(doc, to: out, expectedPages: count)
            return ToolProduct(files: [ProducedFile(url: out)],
                               notes: ["Filled \(filled.count) field\(filled.count == 1 ? "" : "s"). The form is still editable."],
                               text: fieldList)
        }

        // Flatten: redraw every page that shows a field or a comment, with them drawn in.
        var keepAlive: [PDFDocument] = []
        var flattened = 0
        var droppedLinks = 0
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = doc.page(at: index) else { continue }
            let burnable = page.annotations.filter {
                let type = PDFPageOverlay.subtype($0)
                return type != "Link" && type != "Popup"
            }
            guard !burnable.isEmpty else { continue }
            // Hide popups (open comment bubbles) so only the comment icons and markup are burned in.
            for annotation in page.annotations where PDFPageOverlay.subtype(annotation) == "Popup" {
                page.removeAnnotation(annotation)
            }
            droppedLinks += try PDFPageOverlay.rebuild(index, in: doc, keepAlive: &keepAlive)
            flattened += 1
            job.progress(0.3 + Double(index + 1) / Double(count) * 0.6)
        }
        guard flattened > 0 else {
            throw ToolSkip("Nothing to flatten: this PDF has no form fields or comments.")
        }

        let out = job.output(for: job.input, suffix: "-flattened", ext: "pdf")
        try PDFSupport.write(doc, to: out, expectedPages: count)
        _ = keepAlive.count
        var notes: [String] = []
        if !filled.isEmpty { notes.append("Filled \(filled.count) field\(filled.count == 1 ? "" : "s").") }
        notes.append("Flattened \(flattened) page\(flattened == 1 ? "" : "s"): the answers are now part of the page and can't be edited.")
        if droppedLinks > 0 {
            notes.append("\(droppedLinks) link\(droppedLinks == 1 ? "" : "s") to other pages no longer work; web links still do.")
        }
        return ToolProduct(files: [ProducedFile(url: out)], notes: notes, text: fields.isEmpty ? nil : fieldList)
    }

    // MARK: Fields

    static func widgets(in doc: PDFDocument) -> [PDFAnnotation] {
        (0..<doc.pageCount).flatMap { i in
            (doc.page(at: i)?.annotations ?? []).filter { PDFPageOverlay.subtype($0) == "Widget" }
        }
    }

    /// The form's fields in page order, one entry per name.
    static func fields(in doc: PDFDocument) -> [Field] {
        var result: [Field] = []
        var index: [String: Int] = [:]
        for widget in widgets(in: doc) {
            guard let name = widget.fieldName, !name.isEmpty else { continue }
            let kind = Self.kind(of: widget)
            var value = ""
            switch kind {
            case "checkbox": value = widget.buttonWidgetState == .onState ? "yes" : "no"
            case "radio": value = widget.buttonWidgetState == .onState ? (widget.buttonWidgetStateString) : ""
            case "button", "signature": value = ""
            default: value = widget.widgetStringValue ?? ""
            }
            if let i = index[name] {
                if result[i].value.isEmpty { result[i].value = value }
                if kind == "radio", !widget.buttonWidgetStateString.isEmpty, !result[i].choices.contains(widget.buttonWidgetStateString) {
                    result[i].choices.append(widget.buttonWidgetStateString)
                }
                continue
            }
            var choices = widget.choices ?? []
            if kind == "radio", !widget.buttonWidgetStateString.isEmpty { choices = [widget.buttonWidgetStateString] }
            index[name] = result.count
            result.append(Field(name: name, kind: kind, value: value, choices: choices))
        }
        return result
    }

    static func kind(of widget: PDFAnnotation) -> String {
        switch widget.widgetFieldType {
        case .button:
            switch widget.widgetControlType {
            case .checkBoxControl: return "checkbox"
            case .radioButtonControl: return "radio"
            default: return "button"
            }
        case .choice: return "choice"
        case .signature: return "signature"
        default: return "text"
        }
    }

    /// "Fields in this form:" then one line per field: name (kind): current value [choices].
    static func describe(_ fields: [Field]) -> String {
        guard !fields.isEmpty else { return "This PDF has no form fields." }
        var lines = ["Fields in this form (write answers as Name = value):"]
        for f in fields {
            var line = "\(f.name) (\(f.kind))"
            if !f.value.isEmpty { line += ": \(f.value)" }
            if !f.choices.isEmpty && f.kind != "checkbox" { line += " [\(f.choices.joined(separator: ", "))]" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func fill(_ widget: PDFAnnotation, with value: String, fieldName: String) throws {
        switch kind(of: widget) {
        case "checkbox":
            let v = value.lowercased()
            let on = ["yes", "y", "true", "on", "1", "x", "checked", "tick"].contains(v)
            let off = ["no", "n", "false", "off", "0", "", "unchecked"].contains(v)
            guard on || off else {
                throw ToolFailure("“\(fieldName)” is a checkbox, so its answer must be yes or no.")
            }
            widget.buttonWidgetState = on ? .onState : .offState
        case "radio":
            let option = widget.buttonWidgetStateString
            widget.buttonWidgetState = option.caseInsensitiveCompare(value) == .orderedSame ? .onState : .offState
        case "button", "signature":
            throw ToolFailure("“\(fieldName)” can't be filled with text.", suggestion: "Use Sign PDF for signatures.")
        case "choice":
            let choices = widget.choices ?? []
            if !choices.isEmpty, !choices.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
                throw ToolFailure("“\(value)” isn't one of the choices for “\(fieldName)”.",
                                  suggestion: "Choose one of: \(choices.joined(separator: ", ")).")
            }
            widget.widgetStringValue = choices.first { $0.caseInsensitiveCompare(value) == .orderedSame } ?? value
        default:
            widget.widgetStringValue = value
        }
    }

    /// "Name = Jane; Agree = yes" or one answer per line → [(name, value)], in order.
    static func parseValues(_ text: String) throws -> [(String, String)] {
        var result: [(String, String)] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == ";" }) {
            let part = raw.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            guard let eq = part.firstIndex(of: "=") else {
                throw ToolFailure("“\(part)” isn't an answer.", suggestion: "Write each one as Field name = value.")
            }
            let name = part[..<eq].trimmingCharacters(in: .whitespaces)
            let value = part[part.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                throw ToolFailure("“\(part)” has no field name.", suggestion: "Write each one as Field name = value.")
            }
            result.append((name, value))
        }
        return result
    }
}
