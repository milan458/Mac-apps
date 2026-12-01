import AppKit
import FitCore

/// Finder right-click › Services: "Compress with FileCaddy", "Convert Images with FileCaddy",
/// "Merge PDFs with FileCaddy", "Open in FileCaddy". Declared under NSServices in Info.plist
/// (project.yml); each NSMessage names one of these methods.
@MainActor
public final class FinderServices: NSObject {
    private let model: AppModel
    private let showMainWindow: () -> Void

    public init(model: AppModel, showMainWindow: @escaping () -> Void) {
        self.model = model
        self.showMainWindow = showMainWindow
    }

    /// Compresses straight away with each tool's last-used settings, then shows the results.
    @objc public func compressFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let files = FileIntake.expand(Self.fileURLs(pboard))
        let groups: [(FileKind, String)] = [(.video, "compress-video"), (.pdf, "compress-pdf"), (.image, "compress-images")]
        var first: String?
        for (kind, toolID) in groups {
            let matching = files.filter { FileKind.of($0) == kind }
            guard !matching.isEmpty, let w = model.workspace(for: toolID) else { continue }
            w.add(matching)
            model.run(w)
            first = first ?? toolID
        }
        if let first { model.route = .tool(first) } else { model.receive(files) }
        showMainWindow()
    }

    @objc public func convertImages(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        model.open("convert-images", files: FileIntake.expand(Self.fileURLs(pboard)))
        showMainWindow()
    }

    /// Opens Merge PDFs with the files in order, so they can be reordered before merging.
    @objc public func mergePDFs(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        model.open("merge-pdfs", files: FileIntake.expand(Self.fileURLs(pboard)))
        showMainWindow()
    }

    @objc public func openFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        model.route = .home
        model.receive(Self.fileURLs(pboard))
        showMainWindow()
    }

    static func fileURLs(_ pboard: NSPasteboard) -> [URL] {
        let objects = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ?? []
        return objects.compactMap { $0 as? URL }
    }
}
