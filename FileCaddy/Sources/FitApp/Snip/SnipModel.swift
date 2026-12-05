import AppKit
import Carbon.HIToolbox
import CoreGraphics
import FitCore
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// The parts of Snip Screen that don't need a window: what a snip is made of, how it's drawn into
// the final picture, file names and formats, and which shortcuts it may use.

/// What to capture.
public enum SnipMode: String, Sendable, CaseIterable {
    /// Drag a rectangle (press Space to switch to a window, as with ⇧⌘4).
    case region
    /// Click a window.
    case window
    /// The whole screen the pointer is on.
    case screen

    public var title: String {
        switch self {
        case .region: return "Snip Screen"
        case .window: return "Snip Window"
        case .screen: return "Snip Full Screen"
        }
    }
}

public enum SnipFormat: String, Codable, Sendable, CaseIterable {
    case png, jpg

    public var title: String { self == .png ? "PNG" : "JPG" }
    public var utType: UTType { self == .png ? .png : .jpeg }

    /// The image encoded in this format. JPG has no transparency, so it goes onto white.
    public func data(for image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, utType.identifier as CFString, 1, nil) else { return nil }
        var img = image
        var props: [CFString: Any] = [:]
        if self == .jpg {
            img = SnipRenderer.flattened(image) ?? image
            props[kCGImageDestinationLossyCompressionQuality] = 0.9
        }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

/// The colours the pen comes in.
public enum SnipColor: String, CaseIterable, Sendable {
    case red, yellow, green, blue, black, white

    var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .red: return (1, 0.23, 0.19)
        case .yellow: return (1, 0.8, 0)
        case .green: return (0.2, 0.78, 0.35)
        case .blue: return (0, 0.48, 1)
        case .black: return (0.1, 0.1, 0.1)
        case .white: return (1, 1, 1)
        }
    }

    public var cgColor: CGColor { CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1) }
    public var color: Color { Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2) }
    public var title: String { rawValue.capitalized }
}

/// One mark on a snip, in the captured image's pixels (origin top left).
public struct SnipAnnotation: Equatable, Identifiable {
    public enum Kind: Equatable {
        case arrow(from: CGPoint, to: CGPoint)
        case rectangle(CGRect)
        case highlight(CGRect)
        /// Pixelates what's under it, so names and numbers can't be read.
        case pixelate(CGRect)
        /// Text whose top left corner is at the point.
        case text(String, at: CGPoint)
    }

    public let id: UUID
    public var kind: Kind
    public var color: SnipColor

    public init(_ kind: Kind, color: SnipColor = .red) {
        id = UUID()
        self.kind = kind
        self.color = color
    }
}

/// Everything done to a snip: the marks in order and the crop. A value, so undo is a list of them.
public struct SnipDocument: Equatable {
    public var annotations: [SnipAnnotation] = []
    /// What's kept, in image pixels (origin top left); nil keeps the whole capture.
    public var crop: CGRect?

    public init(annotations: [SnipAnnotation] = [], crop: CGRect? = nil) {
        self.annotations = annotations
        self.crop = crop
    }
}

/// Sizes that scale with the capture, so marks look the same on a Retina and a normal screen.
public enum SnipStyle {
    public static func lineWidth(for size: CGSize) -> CGFloat {
        max(2, (min(size.width, size.height) / 220).rounded())
    }

    public static func fontSize(for size: CGSize) -> CGFloat {
        max(14, (min(size.width, size.height) / 30).rounded())
    }

    public static func pixelBlock(for size: CGSize) -> Int {
        max(6, Int(min(size.width, size.height) / 80))
    }

    static func font(size: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: .semibold)
    }
}

/// Draws a snip's marks onto the captured picture and crops it: what Copy, Save and drag-out give.
public enum SnipRenderer {
    public static func render(_ base: CGImage, _ document: SnipDocument) -> CGImage? {
        let width = base.width, height = base.height
        let space = (base.colorSpace?.model == .rgb ? base.colorSpace : nil) ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.draw(base, in: bounds)
        // From here on, y goes down, like the image's pixels and the editor's view.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        let size = CGSize(width: width, height: height)
        for annotation in document.annotations {
            draw(annotation, in: ctx, size: size)
        }
        guard let full = ctx.makeImage() else { return nil }
        guard let crop = document.crop?.integral.intersection(bounds), !crop.isNull, crop.width >= 1, crop.height >= 1 else { return full }
        return full.cropping(to: crop)
    }

    static func draw(_ annotation: SnipAnnotation, in ctx: CGContext, size: CGSize) {
        let line = SnipStyle.lineWidth(for: size)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch annotation.kind {
        case .rectangle(let r):
            let rect = r.standardized
            ctx.setStrokeColor(annotation.color.cgColor)
            ctx.setLineWidth(line)
            ctx.setLineJoin(.round)
            ctx.stroke(rect.insetBy(dx: line / 2, dy: line / 2))
        case .highlight(let r):
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(annotation.color.cgColor.copy(alpha: 0.45) ?? annotation.color.cgColor)
            ctx.fill(r.standardized)
        case .arrow(let from, let to):
            drawArrow(from: from, to: to, width: line, color: annotation.color.cgColor, in: ctx)
        case .pixelate(let r):
            pixelate(r.standardized.integral.intersection(CGRect(origin: .zero, size: size)), block: SnipStyle.pixelBlock(for: size), in: ctx)
        case .text(let text, let point):
            drawText(text, at: point, fontSize: SnipStyle.fontSize(for: size), color: annotation.color, in: ctx)
        }
    }

    /// The arrow's head as three points (tip first), for drawing it here and in the editor.
    public static func arrowHead(from: CGPoint, to: CGPoint, width: CGFloat) -> [CGPoint] {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = max(hypot(dx, dy), 0.001)
        let head = min(width * 4 + 6, length * 0.6)
        let ux = dx / length, uy = dy / length
        let base = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
        let half = head * 0.55
        return [to, CGPoint(x: base.x - uy * half, y: base.y + ux * half), CGPoint(x: base.x + uy * half, y: base.y - ux * half)]
    }

    static func drawArrow(from: CGPoint, to: CGPoint, width: CGFloat, color: CGColor, in ctx: CGContext) {
        let head = arrowHead(from: from, to: to, width: width)
        let shaftEnd = CGPoint(x: (head[1].x + head[2].x) / 2, y: (head[1].y + head[2].y) / 2)
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.move(to: from)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()
        ctx.move(to: head[0])
        ctx.addLine(to: head[1])
        ctx.addLine(to: head[2])
        ctx.closePath()
        ctx.fillPath()
    }

    /// Shrinks what's under `rect` to one pixel per block and blows it back up without smoothing.
    static func pixelate(_ rect: CGRect, block: Int, in ctx: CGContext) {
        guard !rect.isNull, rect.width >= 2, rect.height >= 2, let current = ctx.makeImage(),
              let region = current.cropping(to: rect) else { return }
        let w = max(1, Int((rect.width / CGFloat(block)).rounded(.up)))
        let h = max(1, Int((rect.height / CGFloat(block)).rounded(.up)))
        let space = region.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(region, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let tiny = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        // The context is flipped; flip back locally so the picture isn't drawn upside down.
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setBlendMode(.copy)
        ctx.draw(tiny, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    static func drawText(_ text: String, at point: CGPoint, fontSize: CGFloat, color: SnipColor, in ctx: CGContext) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let shadow = NSShadow()
        shadow.shadowColor = (color == .white || color == .yellow) ? NSColor.black.withAlphaComponent(0.6) : NSColor.white.withAlphaComponent(0.8)
        shadow.shadowBlurRadius = max(2, fontSize / 8)
        shadow.shadowOffset = .zero
        let attributes: [NSAttributedString.Key: Any] = [
            .font: SnipStyle.font(size: fontSize),
            .foregroundColor: NSColor(cgColor: color.cgColor) ?? .red,
            .shadow: shadow,
        ]
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSAttributedString(string: trimmed, attributes: attributes).draw(at: point)
        NSGraphicsContext.current = previous
    }

    /// The image on white (JPG has no transparency; window snips have a transparent shadow).
    static func flattened(_ image: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }
}

/// File names for snips: "Snip 2026-12-05 at 14.03.22.png", like macOS names screenshots.
public enum SnipNaming {
    public static func fileName(for date: Date, format: SnipFormat, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Snip \(f.string(from: date)).\(format.rawValue)"
    }

    /// A name in `folder` that isn't taken yet ("… 2.png" if needed).
    public static func url(in folder: URL, for date: Date, format: SnipFormat, timeZone: TimeZone = .current) -> URL {
        OutputNaming.uniqueURL(in: folder, preferredName: fileName(for: date, format: format, timeZone: timeZone))
    }
}

/// A system-wide shortcut for Snip Screen: key code and Carbon modifiers, plus how to show it.
public struct SnipShortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    /// "⌃⇧S".
    public var display: String

    public init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        display = text + (Self.specialKeys[Int(keyCode)] ?? key.uppercased())
    }

    /// From a key press in the Settings recorder.
    public init(event: NSEvent) {
        var mods: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: mods, key: event.charactersIgnoringModifiers ?? "")
    }

    static let specialKeys: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    /// macOS's own screenshot shortcuts: ⇧⌘3, ⇧⌘4, ⇧⌘5, ⇧⌘6, with or without ⌃.
    static let screenshotKeys: Set<Int> = [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6]

    /// Esc on its own: stops recording a shortcut.
    public static func isPlainEscape(_ event: NSEvent) -> Bool {
        Int(event.keyCode) == kVK_Escape && event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }

    /// Why this shortcut can't be used, or nil if it's fine.
    public var problem: String? {
        let key = Int(keyCode)
        let control = modifiers & UInt32(controlKey) != 0, option = modifiers & UInt32(optionKey) != 0
        let shift = modifiers & UInt32(shiftKey) != 0, command = modifiers & UInt32(cmdKey) != 0
        if command && shift && !option && Self.screenshotKeys.contains(key) {
            return "\(display) is macOS's own screenshot shortcut. Choose another, such as ⌃⇧S."
        }
        if key == kVK_Space && control && option && !command && !shift {
            return "⌃⌥Space opens FileCaddy's tool search. Choose another, such as ⌃⇧S."
        }
        if [kVK_Escape, kVK_Return, kVK_Tab, kVK_Delete].contains(key) {
            return "\(display) is needed for typing. Choose another, such as ⌃⇧S."
        }
        if Self.functionKeys.contains(key) { return nil }
        if !control && !option {
            return "Include ⌃ or ⌥, so the shortcut doesn't take over a key other apps use (for example ⌃⇧S)."
        }
        return nil
    }
}
