import AppKit
import FitCore
import Observation
import SwiftUI

/// The six colour themes. A theme sets the accent: buttons, selection, charts and the top bar.
/// File kinds keep their own colours (see `KindStyle`) whatever the theme.
public enum AppThemeID: String, CaseIterable, Identifiable, Codable, Sendable {
    case meadow, ocean, sunset, grape, rose, graphite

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
        }
    }

    /// Dark-mode gradient: brighter, so it holds up on a dark window.
    var darkPair: (top: UInt32, bottom: UInt32) {
        switch self {
        case .meadow: return (0x4ADE80, 0x22A355)
        case .ocean: return (0x7DD3FC, 0x0284C7)
        case .sunset: return (0xFDBA74, 0xEA580C)
        case .grape: return (0xC4B5FD, 0x7C3AED)
        case .rose: return (0xFDA4AF, 0xE11D48)
        case .graphite: return (0xD1D5DB, 0x6B7280)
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
        }
    }

    public var accent: Color { .dynamic(light: lightPair.bottom, dark: darkPair.bottom) }
    public var accentTop: Color { .dynamic(light: lightPair.top, dark: darkPair.top) }
    public var tint: Color { .dynamic(light: lightTint, dark: darkPair.bottom, darkAlpha: 0.22) }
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
    public nonisolated(unsafe) static let shared = ThemeStore()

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
    /// Shows the palette button next to Settings in the top bar.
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
        case .audio: return (0xFFC24D, 0xEE8B00)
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
        case .video: return .dynamic(light: 0xFFF1EB, dark: 0x2B1C16)
        case .audio: return .dynamic(light: 0xFFF6E5, dark: 0x2A2213)
        case .images: return .dynamic(light: 0xEBF5FE, dark: 0x14212F)
        case .pdf: return .dynamic(light: 0xF4EFFE, dark: 0x211A33)
        case .files: return .dynamic(light: 0xE7F8F5, dark: 0x112622)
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
            .foregroundStyle(.white)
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
    static func dynamic(light: UInt32, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : 1)
        })
    }
}
