import AppKit
import FitCore
import FitTools

/// Batch Print: the print dialog, shown once before a run. The chosen printer, copies and
/// two-sided setting go into the tool's options (so they show and are remembered); the rest of
/// the dialog's settings (paper, quality, tray) go to the tool as an in-memory token.
@MainActor
enum PrintSetup {
    /// Shows the dialog for `workspace`'s options. False when the dialog was cancelled.
    static func ask(_ workspace: ToolWorkspace) -> Bool {
        // With no printer the tool itself explains what to do.
        guard !NSPrinter.printerNames.isEmpty else { return true }
        let options = workspace.options
        let info = NSPrintInfo(dictionary: [:])
        let wanted = options.string("printer")
        if !wanted.isEmpty, let printer = NSPrinter(name: wanted) { info.printer = printer }
        let settings = OpaquePointer(info.pmPrintSettings())
        _ = PMSetCopies(settings, UInt32(max(1, min(99, options.int("copies") ?? 1))), false)
        let duplex: PMDuplexMode
        switch options.string("twoSided") {
        case "long": duplex = PMDuplexMode(kPMDuplexNoTumble)
        case "short": duplex = PMDuplexMode(kPMDuplexTumble)
        default: duplex = PMDuplexMode(kPMDuplexNone)
        }
        _ = PMSetDuplex(settings, duplex)
        info.updateFromPMPrintSettings()

        let panel = NSPrintPanel()
        panel.options = [.showsCopies, .showsPaperSize, .showsOrientation, .showsPageSetupAccessory]
        guard panel.runModal(with: info) == NSApplication.ModalResponse.OK.rawValue else { return false }

        let chosen = OpaquePointer(info.pmPrintSettings())
        var copies: UInt32 = 1
        _ = PMGetCopies(chosen, &copies)
        var mode = PMDuplexMode(kPMDuplexNone)
        _ = PMGetDuplex(chosen, &mode)
        options.set("printer", .string(info.printer.name))
        options.set("copies", .int(Int(max(1, min(99, copies)))))
        options.set("twoSided", .string(mode == PMDuplexMode(kPMDuplexNoTumble) ? "long"
                                        : mode == PMDuplexMode(kPMDuplexTumble) ? "short" : "off"))
        options.set("dialog", .string(BatchPrintSetup.register(info)))
        return true
    }
}
