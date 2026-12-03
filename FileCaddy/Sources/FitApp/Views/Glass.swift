import AppKit
import SwiftUI

/// The window's base: the desktop, blurred, under a thin wash of the theme with soft light in the
/// corners. Panes are see-through and sit on this. With Reduce Transparency on, it's a solid colour.
struct GlassBackdrop: View {
    /// Less see-through, for sheets and settings, where text sits right on the backdrop.
    var dense = false
    /// The main window: dark, clear glass in both appearances, so white text reads over any desktop.
    var clear = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = ThemeStore.shared.theme
        let dark = scheme == .dark
        ZStack {
            if clear {
                if reduceTransparency {
                    Rectangle().fill(theme.clearBase(dark: dark))
                } else {
                    // Clear lets more of the desktop through; the neutral wash only keeps white text readable.
                    DesktopBlur(dark: true, material: theme.isClear ? .hudWindow : .underWindowBackground)
                    Rectangle().fill(theme.isClear ? Color.black.opacity(dark ? 0.42 : 0.16) : theme.clearBase(dark: dark).opacity(dark ? 0.62 : 0.4))
                }
            } else if reduceTransparency {
                Rectangle().fill(theme.ground)
            } else {
                DesktopBlur()
                // Enough wash that text stays readable over any wallpaper.
                Rectangle().fill(theme.ground.opacity(dense ? 0.82 : dark ? 0.66 : 0.5))
            }
            GeometryReader { geo in
                let reach = max(geo.size.width, geo.size.height)
                glow(theme.glowA, at: .topLeading, reach: reach * 0.75, opacity: dark ? 0.42 : 0.5)
                glow(theme.glowB, at: .bottomTrailing, reach: reach * 0.8, opacity: dark ? 0.4 : 0.5)
                glow(theme.glowC, at: UnitPoint(x: 0.72, y: -0.05), reach: reach * 0.5, opacity: dark ? 0.26 : 0.42)
            }
            .opacity(theme.isClear ? 0 : dense ? 0.5 : clear ? (dark ? 0.2 : 0.26) : 1)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, at center: UnitPoint, reach: CGFloat, opacity: Double) -> some View {
        Rectangle().fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: center, startRadius: 0, endRadius: reach))
    }
}

/// The desktop and other windows behind this one, blurred by macOS.
private struct DesktopBlur: NSViewRepresentable {
    var dark = false
    var material = NSVisualEffectView.Material.underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = material
        view.state = .active
        if dark { view.appearance = NSAppearance(named: .darkAqua) }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.material != material { view.material = material }
    }
}

/// Bright at the top edge, fading down: the light a sheet of glass catches.
private struct GlassRim<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        if contrast == .increased {
            shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 1)
        } else {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.36 : 0.95), .white.opacity(dark ? 0.07 : 0.4), .white.opacity(dark ? 0.16 : 0.65)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }
}

private struct GlassPane: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                if reduceTransparency {
                    shape.fill(Theme.card)
                } else {
                    shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.16 : 0.72), .white.opacity(dark ? 0.1 : 0.52)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .clipShape(shape)
            .overlay { GlassRim(shape: shape).allowsHitTesting(false) }
            .background { GlassShadow(shape: shape) }
    }
}

/// A soft shadow around the glass only, so it doesn't darken what shows through.
private struct GlassShadow: View {
    let shape: RoundedRectangle
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        shape.fill(Color.black.opacity(scheme == .dark ? 0.4 : 0.16))
            .blur(radius: 9)
            .offset(y: 4)
            .mask {
                ZStack {
                    Rectangle().padding(-40)
                    shape.blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .allowsHitTesting(false)
    }
}

/// A card on the glass: near-white with dark text, or dark glass in the dark appearance.
private struct CardPane: ViewModifier {
    let radius: CGFloat
    @Environment(\.appScheme) private var appScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = appScheme == .dark
        content
            .foregroundStyle(dark ? .white : Color(hex: 0x1B2428), dark ? .white.opacity(0.78) : Color(hex: 0x56626A))
            .background {
                shape.fill(dark ? Color(hex: ThemeStore.shared.theme.isClear ? 0x161616 : 0x151C20, alpha: reduceTransparency ? 1 : 0.72) : Color.white.opacity(reduceTransparency ? 1 : 0.94))
            }
            .clipShape(shape)
            .overlay { GlassRim(shape: shape).allowsHitTesting(false) }
            .environment(\.colorScheme, appScheme)
            .environment(\.surface, .card)
    }
}

private struct AppSchemeKey: EnvironmentKey { static let defaultValue = ColorScheme.light }

extension EnvironmentValues {
    /// The app's own light or dark appearance. Content on the window's glass is always drawn as dark.
    var appScheme: ColorScheme {
        get { self[AppSchemeKey.self] }
        set { self[AppSchemeKey.self] = newValue }
    }
}

/// What text sits on, so quieter text stays readable there.
enum Surface { case window, glass, card }

private struct SurfaceKey: EnvironmentKey { static let defaultValue = Surface.window }

extension EnvironmentValues {
    var surface: Surface {
        get { self[SurfaceKey.self] }
        set { self[SurfaceKey.self] = newValue }
    }
}

/// Secondary text. The system's is too faint on clear glass, so this one knows what it's on.
struct QuietStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        switch environment.surface {
        case .window: return Color.secondary
        case .glass: return Color.white.opacity(0.84)
        case .card: return environment.colorScheme == .dark ? Color.white.opacity(0.78) : Color(hex: 0x56626A)
        }
    }
}

extension ShapeStyle where Self == QuietStyle {
    static var quiet: QuietStyle { QuietStyle() }
}

/// Ordinary buttons and menus on the glass.
struct GlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.5))
            .padding(.horizontal, 13)
            .frame(minHeight: 30)
            .background(Color.white.opacity(configuration.isPressed ? 0.28 : 0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.28)))
            .contentShape(Capsule())
    }
}

private struct OnGlass: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white, .white.opacity(0.84))
            .environment(\.colorScheme, .dark)
            .environment(\.appScheme, scheme)
            .environment(\.surface, .glass)
            .buttonStyle(GlassButtonStyle())
            .menuStyle(.button)
    }
}

private struct OffGlass: ViewModifier {
    @Environment(\.appScheme) private var appScheme

    func body(content: Content) -> some View {
        content.foregroundStyle(Color.primary, Color.secondary).environment(\.colorScheme, appScheme).environment(\.surface, .window)
    }
}

extension View {
    /// White text and dark-mode controls, for what sits on the window's glass.
    func onGlass() -> some View { modifier(OnGlass()) }
    /// Back to the app's own appearance, for popovers.
    func offGlass() -> some View { modifier(OffGlass()) }
    /// A near-white card on the glass.
    func card(radius: CGFloat = 20) -> some View { modifier(CardPane(radius: radius)) }

    /// A sheet of glass: a pane of the window, or a card on it.
    func pane(radius: CGFloat = Theme.paneRadius) -> some View { modifier(GlassPane(radius: radius)) }

    /// A bright edge for a small glass part.
    func glassRim<S: InsettableShape>(_ shape: S) -> some View {
        overlay { GlassRim(shape: shape).allowsHitTesting(false) }
    }

    /// A tile inside a pane.
    func tile(padding: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
        return self.padding(padding).background(Theme.field, in: shape).glassRim(shape)
    }

    /// Frosted glass floating on a picture or on the stage. Dark enough underneath for white text.
    func stageGlass<S: InsettableShape>(_ shape: S, dim: Double = 0.42) -> some View {
        foregroundStyle(.white)
            .background(Color.black.opacity(dim), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .glassRim(shape)
            .environment(\.colorScheme, .dark)
    }

    /// The panel with progress and results that floats on the stage.
    func stagePanel() -> some View {
        padding(.horizontal, 22).padding(.vertical, 18)
            .stageGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// The theme's light behind the big drop area: deep enough for white text, with soft pools of
/// colour that show through the glass in front.
struct StageLight: View {
    var theme = ThemeStore.shared.theme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let reach = max(w, h)
            ZStack {
                Rectangle().fill(theme.stage)
                Rectangle().fill(RadialGradient(colors: [theme.stageGlowA.opacity(0.85), .clear], center: .topLeading, startRadius: 0, endRadius: reach * 0.75))
                Rectangle().fill(RadialGradient(colors: [theme.stageGlowB.opacity(0.8), .clear], center: .bottomTrailing, startRadius: 0, endRadius: reach * 0.7))
            }
        }
        .clipped()
        // Clipping hides the light outside the stage but leaves it clickable, over the sidebar.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
