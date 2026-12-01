import Foundation

/// Describes how to edit one option of a tool's JSON options in a form. Each tool's form is a
/// short list of these (see ToolForms.swift); hero tools add custom panels on top.
public struct OptionField: Identifiable, Sendable {
    public enum Kind: Sendable {
        /// Checkbox.
        case toggle
        /// Segmented control (≤ 4 choices) or pop-up menu (more). Values are the JSON strings.
        case choice([Choice])
        /// Whole number with a stepper. `optional` = empty means "no limit" (key removed).
        case integer(range: ClosedRange<Int>, unit: String?, optional: Bool)
        /// Decimal slider (e.g. quality 0…1).
        case slider(range: ClosedRange<Double>, step: Double, lowLabel: String, highLabel: String)
        /// Free text. `optional` = empty removes the key.
        case text(placeholder: String, optional: Bool)
        /// Password field, never saved between launches.
        case secret(placeholder: String)
        /// "Fit under" chips for these targets plus Custom; stores the target id or a size like "8 MB".
        case sizeTarget([SizeTarget])
        /// A file chosen with an Open panel; stores its path.
        case file(allowedExtensions: [String])
        /// A colour as "#RRGGBB".
        case color
    }

    public struct Choice: Hashable, Sendable {
        public let value: String
        public let label: String
        public init(_ value: String, _ label: String) {
            self.value = value
            self.label = label
        }
    }

    /// Shown only when another option has one of these values.
    public struct Condition: Sendable {
        public let key: String
        public let values: [String]
        public init(_ key: String, in values: [String]) {
            self.key = key
            self.values = values
        }
    }

    public var id: String { key }
    public let key: String
    public let label: String
    public let kind: Kind
    public let help: String?
    /// Lives under the collapsed "Advanced" disclosure.
    public let advanced: Bool
    public let visibleWhen: Condition?

    public init(_ key: String, _ label: String, _ kind: Kind, help: String? = nil, advanced: Bool = false, visibleWhen: Condition? = nil) {
        self.key = key
        self.label = label
        self.kind = kind
        self.help = help
        self.advanced = advanced
        self.visibleWhen = visibleWhen
    }
}
