import AppKit
import FitCore
import SwiftUI

/// Scan Document: take the photos (or a scan) with an iPhone through Continuity Camera. macOS
/// adds Take Photo and Scan Documents to a menu item marked `importFromDeviceIdentifier`, and
/// hands the result to the first responder through `NSServicesMenuRequestor`.
/// Imports are saved in the typed-links folder (`WebLinks.folder`), so the PDF goes to Downloads.
struct ContinuityCameraField: View {
    let workspace: ToolWorkspace
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "iphone").foregroundStyle(.quiet).accessibilityHidden(true)
                Text("Use your iPhone's camera")
                Spacer()
                ContinuityCameraButton(title: "Import from iPhone…") { result in
                    switch result {
                    case .success(let url):
                        error = nil
                        workspace.add([url])
                    case .failure(let failure):
                        error = failure.description
                    }
                }
                .fixedSize()
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("Choose Scan Documents or Take Photo. Your iPhone needs to be nearby with Wi-Fi and Bluetooth on, signed in to the same Apple Account. Scans are saved to Downloads.")
                    .font(.caption).foregroundStyle(.quiet)
            }
        }
        .padding(14)
        .pane()
    }
}

struct ContinuityCameraButton: NSViewRepresentable {
    let title: String
    let onImport: (Result<URL, ToolFailure>) -> Void

    func makeNSView(context: Context) -> DeviceImportButton {
        let button = DeviceImportButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.target = button
        button.action = #selector(DeviceImportButton.showMenu(_:))
        button.onImport = onImport
        return button
    }

    func updateNSView(_ button: DeviceImportButton, context: Context) {
        button.title = title
        button.onImport = onImport
    }
}

final class DeviceImportButton: NSButton, NSServicesMenuRequestor {
    var onImport: ((Result<URL, ToolFailure>) -> Void)?

    static let imageTypes: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (NSPasteboard.PasteboardType("public.heic"), "heic"),
        (NSPasteboard.PasteboardType("public.jpeg"), "jpg"),
        (.png, "png"),
        (.tiff, "tiff"),
    ]

    override var acceptsFirstResponder: Bool { true }

    @objc func showMenu(_ sender: Any?) {
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        let item = NSMenuItem(title: "Import from iPhone or iPad", action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(item)
        let below = isFlipped ? bounds.height + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: below), in: self)
    }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        if sendType == nil, let returnType,
           returnType == .pdf || NSImage.imageTypes.contains(returnType.rawValue) {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        do {
            let url = try Self.save(pasteboard)
            onImport?(.success(url))
            return true
        } catch {
            onImport?(.failure((error as? ToolFailure)
                ?? ToolFailure("Couldn't save what came from the iPhone.", suggestion: error.localizedDescription)))
            return false
        }
    }

    /// Writes the scan (PDF) or photo from the pasteboard to a file.
    static func save(_ pasteboard: NSPasteboard) throws -> URL {
        let folder = WebLinks.folder.appendingPathComponent("iPhone", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stamp = formatter.string(from: Date())
        if let data = pasteboard.data(forType: .pdf) {
            let url = unique(folder.appendingPathComponent("iPhone Scan \(stamp).pdf"))
            try data.write(to: url)
            return url
        }
        for (type, ext) in imageTypes {
            guard let data = pasteboard.data(forType: type) else { continue }
            let url = unique(folder.appendingPathComponent("iPhone Photo \(stamp).\(ext)"))
            try data.write(to: url)
            return url
        }
        throw ToolFailure("Nothing came back from the iPhone.", suggestion: "Try again, and tap Use Photo or Save on the iPhone.")
    }

    private static func unique(_ url: URL) -> URL {
        var candidate = url
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = url.deletingPathExtension().lastPathComponent
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(base) \(n)").appendingPathExtension(url.pathExtension)
            n += 1
        }
        return candidate
    }
}
