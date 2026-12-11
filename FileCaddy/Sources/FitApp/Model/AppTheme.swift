import AppKit
import FitCore
import FitTools
import Observation
import SwiftUI

/// Six colour themes, and Clear: glass with no colour over it. A theme sets the accent: buttons, selection, charts and the top bar.
/// File kinds keep their own colours (see `KindStyle`) whatever the theme.
public enum AppThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case meadow, ocean, sunset, grape, rose, graphite, clear

    public var id: String { rawValue }
    public var name: String { rawValue.capitalized }

    /// Light-mode gradient: lighter top, deeper bottom. The bottom is the solid accent (white text on it reads).
    var lightPair: (top: UInt32, bottom: UInt32) {
        switch self {
        case .meadow: return (0x34C46A, 0x15803D)
        case .ocean: return (0x38BDF8, 0x0369A1)
        case .sunset: return (0xFB923C, 0xC2410C)
        case .grape: return (0xA78BFA, 0x6D28D9)
        case .rose: return (0xFB7185, 0xBE123C)
        case .graphite: return (0x6B7280, 0x1F2937)
        case .clear: return (0x565656, 0x1D1D1D)
        }
    }

    /// Dark-mode gradient: bright, with dark text on it (see `Theme.onAccent`).
    var darkPair: (top: UInt32, bottom: UInt32) {
        switch self {
        case .meadow: return (0x7BE3A8, 0x5FD394)
        case .ocean: return (0x8AD4FA, 0x5CBDF2)
        case .sunset: return (0xFFC08A, 0xFBA25C)
        case .grape: return (0xCDBDFF, 0xB59DFB)
        case .rose: return (0xFFB3BE, 0xFB8FA0)
        case .graphite: return (0xE3E6EA, 0xC6CBD3)
        case .clear: return (0xFFFFFF, 0xF2F2F2)
        }
    }

    /// Very light tint of the accent for selected rows and soft fills.
    var lightTint: UInt32 {
        switch self {
        case .meadow: return 0xE7F5EC
        case .ocean: return 0xE3F2FB
        case .sunset: return 0xFFEFE5
        case .grape: return 0xF0EAFE
        case .rose: return 0xFFE8EC
        case .graphite: return 0xEEEFF1
        case .clear: return 0xF0F0F0
        }
    }

    public var accent: Color { .dynamic(light: lightPair.bottom, dark: darkPair.bottom) }
    public var accentTop: Color { .dynamic(light: lightPair.top, dark: darkPair.top) }
    public var tint: Color { .dynamic(light: lightTint, dark: darkPair.bottom, darkAlpha: 0.22) }

    // Surfaces carry a little of the theme's hue, so the whole window belongs to the theme.
    /// No wash of colour and no coloured light: only the desktop shows through.
    var isClear: Bool { self == .clear }
    private var hue: UInt32 { lightPair.bottom }
    private func surface(light: UInt32, _ l: Double, dark: UInt32, _ d: Double) -> Color {
        isClear ? .dynamic(light: light == 0xFFFFFF ? light : 0xEBEBEB, dark: 0x161616) : .dynamic(light: Self.mix(light, hue, l), dark: Self.mix(dark, hue, d))
    }
    /// The window behind the panes.
    public var ground: Color { surface(light: 0xE4E6E5, 0.05, dark: 0x0D1110, 0.06) }
    /// Panes and cards.
    public var panel: Color { surface(light: 0xFFFFFF, 0, dark: 0x1B2421, 0.06) }
    /// Tiles and rows inside a pane.
    public var field: Color { .dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.55, darkAlpha: 0.09) }
    /// Sunken tracks: search fields, segmented controls.
    public var well: Color { .dynamic(light: isClear ? 0x000000 : Self.mix(0x1F2A26, hue, 0.2), dark: 0x000000, lightAlpha: 0.09, darkAlpha: 0.28) }

    /// The window's clear glass: a blue-grey with a little of the theme's hue.
    func clearBase(dark: Bool) -> Color { isClear ? Color(hex: dark ? 0x101010 : 0x2E2E2E) : Color(hex: dark ? Self.mix(0x0E1518, hue, 0.08) : Self.mix(0x26343C, hue, 0.12)) }

    // The coloured light in the window's corners: the theme's own colour and two neighbours of it.
    private var glows: (a: UInt32, b: UInt32, c: UInt32) {
        switch self {
        case .meadow: return (0x2FBF71, 0x1FA8A0, 0xB7E36A)
        case .ocean: return (0x2E9BEF, 0x5B7CFA, 0x5FE0E6)
        case .sunset: return (0xFB8A3C, 0xE8527A, 0xFFC857)
        case .grape: return (0x8B5CF6, 0x4F7DF5, 0xE58BEF)
        case .rose: return (0xF4587A, 0xB45CF0, 0xFFB08A)
        case .graphite: return (0x7A8699, 0x566173, 0xC3CAD6)
        case .clear: return (0x8E8E8E, 0x6E6E6E, 0xC8C8C8)
        }
    }
    var glowA: Color { Color(hex: glows.a) }
    var glowB: Color { Color(hex: glows.b) }
    var glowC: Color { Color(hex: glows.c) }
    var stageGlowA: Color { Color(hex: Self.mix(glows.a, isClear ? 0x0C0C0C : 0x06120D, 0.4)) }
    var stageGlowB: Color { Color(hex: Self.mix(glows.b, isClear ? 0x0C0C0C : 0x06120D, 0.4)) }
    /// The big drop area, deep enough for white text in both appearances.
    public var stage: LinearGradient {
        isClear ? LinearGradient(colors: [Color(hex: 0x3A3A3A), Color(hex: 0x1A1A1A)], startPoint: .topLeading, endPoint: .bottomTrailing) :
        LinearGradient(colors: [Color(hex: Self.mix(hue, 0x0B1A14, 0.35)), Color(hex: Self.mix(hue, 0x07120E, 0.62))],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * t).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    public var gradient: LinearGradient {
        LinearGradient(colors: [accentTop, accent], startPoint: .top, endPoint: .bottom)
    }
}

/// Light, dark, or follow the Mac.
public enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto, light, dark
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// The current theme and appearance, remembered between launches. Views read it through
/// `Theme.accent` and friends; Observation re-renders them when it changes.
@Observable
public final class ThemeStore: @unchecked Sendable {
    public static let shared = ThemeStore()

    @ObservationIgnored private let defaults: UserDefaults

    public var theme: AppThemeID {
        didSet { defaults.set(theme.rawValue, forKey: "theme") }
    }
    public var appearance: AppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            applyAppearance()
        }
    }
    /// Shows the palette button next to Settings in the nav bar.
    public var showsThemeButton: Bool {
        didSet { defaults.set(showsThemeButton, forKey: "showsThemeButton") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = AppThemeID(rawValue: defaults.string(forKey: "theme") ?? "") ?? .meadow
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .auto
        showsThemeButton = defaults.object(forKey: "showsThemeButton") as? Bool ?? true
    }

    /// Sets NSApp's appearance. Call once at launch; later changes apply themselves.
    public func applyAppearance() {
        let mode = appearance
        DispatchQueue.main.async {
            switch mode {
            case .auto: NSApp?.appearance = nil
            case .light: NSApp?.appearance = NSAppearance(named: .aqua)
            case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
            }
        }
    }
}

/// Colours per kind of file: one hue each, used for tool icons, file cards and charts.
enum KindStyle {
    static func pair(_ category: ToolCategory) -> (top: UInt32, bottom: UInt32) {
        switch category {
        case .video: return (0xFF8A5B, 0xE8532A)
        case .audio: return (0xE39A1F, 0xB86A00)
        case .images: return (0x5AB8FF, 0x1F7FE0)
        case .pdf: return (0xB18CFF, 0x7C3AED)
        case .files: return (0x34D3BE, 0x0F9488)
        }
    }

    static func color(_ category: ToolCategory) -> Color {
        let p = pair(category)
        return Color(hex: p.bottom)
    }

    static func gradient(_ category: ToolCategory) -> LinearGradient {
        let p = pair(category)
        return LinearGradient(colors: [Color(hex: p.top), Color(hex: p.bottom)], startPoint: .top, endPoint: .bottom)
    }

    /// Soft background behind a file thumbnail of this kind.
    static func soft(_ category: ToolCategory) -> Color {
        switch category {
        case .video: return .dynamic(light: 0xFFE3D6, dark: 0x2B1C16, lightAlpha: 0.6, darkAlpha: 0.55)
        case .audio: return .dynamic(light: 0xFFEBC4, dark: 0x2A2213, lightAlpha: 0.6, darkAlpha: 0.55)
        case .images: return .dynamic(light: 0xD6EBFF, dark: 0x14212F, lightAlpha: 0.6, darkAlpha: 0.55)
        case .pdf: return .dynamic(light: 0xE6DAFF, dark: 0x211A33, lightAlpha: 0.6, darkAlpha: 0.55)
        case .files: return .dynamic(light: 0xCFF3EC, dark: 0x112622, lightAlpha: 0.6, darkAlpha: 0.55)
        }
    }

    static func category(for kind: FileKind) -> ToolCategory {
        switch kind {
        case .video: return .video
        case .audio: return .audio
        case .image: return .images
        case .pdf: return .pdf
        case .other: return .files
        }
    }

    static func category(forTool id: String) -> ToolCategory {
        if id == "heic-to-jpg" { return .images }
        if id == "word-to-pdf" { return .pdf }
        return ToolRegistry.tool(id: id)?.descriptor.categories.first ?? .files
    }
}

/// A rounded, coloured square with a white symbol, like System Settings' icons.
struct KindIcon: View {
    let symbol: String
    let category: ToolCategory
    var size: CGFloat = 20

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(KindStyle.gradient(category), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 0.8, y: 0.6)
            .accessibilityHidden(true)
    }
}

/// Same shape, filled with the current theme's gradient.
struct AccentIcon: View {
    let symbol: String
    var size: CGFloat = 20

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .frame(width: size, height: size)
            .background(Theme.accentGradient, in: shape)
            .shadow(color: .black.opacity(0.15), radius: 0.8, y: 0.6)
            .accessibilityHidden(true)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    /// A colour that switches with the window's light or dark appearance.
    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}
