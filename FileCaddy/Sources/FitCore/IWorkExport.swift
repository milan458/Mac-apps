import Foundation

/// Exporting Pages, Numbers and Keynote files through the apps themselves (Apple Events): which
/// app opens which file, the script that asks it to export, and what its errors mean.
public enum IWorkExport {
    public enum App: String, Sendable, CaseIterable {
        case pages, numbers, keynote

        public init?(fileExtension ext: String) {
            switch ext.lowercased() {
            case "pages": self = .pages
            case "numbers": self = .numbers
            case "key", "keynote": self = .keynote
            default: return nil
            }
        }

        public var name: String {
            switch self {
            case .pages: return "Pages"
            case .numbers: return "Numbers"
            case .keynote: return "Keynote"
            }
        }

        public var bundleID: String { "com.apple.iWork." + name }

        /// The Office format this app exports to, as its scripting dictionary names it, and the extension.
        public var office: (format: String, ext: String, name: String) {
            switch self {
            case .pages: return ("Microsoft Word", "docx", "Word")
            case .numbers: return ("Microsoft Excel", "xlsx", "Excel")
            case .keynote: return ("Microsoft PowerPoint", "pptx", "PowerPoint")
            }
        }
    }

    public static let extensions: Set<String> = ["pages", "numbers", "key"]

    /// PowerPoint files Keynote opens, and spreadsheets Numbers opens (PowerPoint to PDF, Excel to PDF).
    public static let powerPointExtensions: Set<String> = ["pptx", "ppt", "pptm", "ppsx", "pps", "potx"]
    public static let spreadsheetExtensions: Set<String> = ["xlsx", "xls", "xlsm", "xltx", "csv", "tsv"]

    /// The app that opens an Office file for PowerPoint to PDF and Excel to PDF.
    public static func app(forOfficeExtension ext: String) -> App? {
        let e = ext.lowercased()
        if powerPointExtensions.contains(e) { return .keynote }
        if spreadsheetExtensions.contains(e) { return .numbers }
        return nil
    }

    /// True when osascript couldn't compile or run the script's export options (an option this
    /// version of the app doesn't know), so it's worth trying again without them.
    public static func isScriptError(_ message: String) -> Bool {
        guard let code = errorCode(in: message) else { return message.contains("syntax error") }
        return [-2740, -2741, -2753, -1700, -1708, -10000, -10006].contains(code)
    }

    /// Documents that are folders on disk (iWork files saved as packages, RTF with pictures):
    /// dropped or passed as one file, never opened up like a folder.
    public static let packageExtensions: Set<String> = ["pages", "numbers", "key", "rtfd"]

    public static func isDocumentPackage(_ url: URL) -> Bool {
        packageExtensions.contains(url.pathExtension.lowercased())
    }

    /// "office" or "pdf" → the export format's scripting name and the file extension.
    public static func target(for app: App, format: String) -> (format: String, ext: String)? {
        switch format.lowercased() {
        case "office": return (app.office.format, app.office.ext)
        case "pdf": return ("PDF", "pdf")
        default: return nil
        }
    }

    /// An AppleScript taking the input and output paths as its two arguments (so paths never need
    /// quoting). It opens the file, exports it, and closes it without saving, unless the person
    /// already had it open: then it stays open, so their unsaved changes are never thrown away.
    /// `properties` are export options in AppleScript record form ("{export style:SlideWithNotes}").
    public static func script(app: App, exportFormat: String, timeout: Int = 600, properties: String? = nil) -> String {
        let options = properties.map { " with properties \($0)" } ?? ""
        return """
        on run argv
        \tset inFile to POSIX file (item 1 of argv)
        \tset outFile to POSIX file (item 2 of argv)
        \ttell application id "\(app.bundleID)"
        \t\twith timeout of \(timeout) seconds
        \t\t\tset countBefore to count of documents
        \t\t\tset theDoc to open inFile
        \t\t\t-- Opening a file that is already open adds no document.
        \t\t\tset wasOpen to ((count of documents) is countBefore)
        \t\t\ttry
        \t\t\t\texport theDoc to outFile as \(exportFormat)\(options)
        \t\t\ton error errText number errNumber
        \t\t\t\tif not wasOpen then close theDoc saving no
        \t\t\t\terror errText number errNumber
        \t\t\tend try
        \t\t\tif not wasOpen then close theDoc saving no
        \t\tend timeout
        \tend tell
        end run
        """
    }

    /// The plain-language failure for osascript's error output.
    public static func failure(from message: String, app: App, file: String) -> ToolFailure {
        switch errorCode(in: message) ?? 0 {
        case -1743:
            return ToolFailure("FileCaddy isn't allowed to control \(app.name).",
                               suggestion: "Open System Settings › Privacy & Security › Automation, turn on \(app.name) under FileCaddy, then try again.")
        case -1712:
            return ToolFailure("\(app.name) took too long to export “\(file)”.",
                               suggestion: "Open the file in \(app.name) to check it isn't waiting for you (a password or a missing font), then try again.")
        case -600, -609:
            return ToolFailure("\(app.name) quit while exporting “\(file)”.", suggestion: "Open \(app.name), then try again.")
        case -10814, -2700 where message.contains("Can’t get application") || message.contains("Can't get application"):
            return ToolFailure("\(app.name) isn't installed on this Mac.", suggestion: "Get \(app.name) free from the App Store, then try again.")
        case -1728, -43:
            return ToolFailure("\(app.name) couldn't open “\(file)”.",
                               suggestion: "Check it opens in \(app.name). Files from a much newer version of \(app.name) need an update first.")
        default:
            let detail = cleaned(message)
            return ToolFailure("\(app.name) couldn't export “\(file)”." + (detail.isEmpty ? "" : " It said: \(detail)"),
                               suggestion: "Open the file in \(app.name) to check it opens, then try again.")
        }
    }

    /// The number in "execution error: … (-1743)".
    static func errorCode(in message: String) -> Int? {
        guard let open = message.range(of: "(-", options: .backwards),
              let close = message[open.upperBound...].firstIndex(of: ")") else { return nil }
        return Int(message[open.upperBound..<close]).map { -$0 }
    }

    static func cleaned(_ message: String) -> String {
        var s = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: "execution error: ") { s = String(s[r.upperBound...]) }
        if let r = s.range(of: " (-", options: .backwards) { s = String(s[..<r.lowerBound]) }
        return String(s.prefix(200))
    }
}
