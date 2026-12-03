import AppKit
import SwiftUI

/// The window's base: the desktop, blurred, under a thin wash of the theme with soft light in the
/// corners. Panes are see-through and sit on this. With Reduce Transparency on, it's a solid colour.
struct GlassBackdrop: View {
    /// Less see-through, for sheets and settings, where text sits right on the backdrop.
    var dense = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = ThemeStore.shared.theme
        let dark = scheme == .dark
        ZStack {
            if reduceTransparency {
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
            .opacity(dense ? 0.5 : 1)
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
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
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
                    shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.11 : 0.72), .white.opacity(dark ? 0.04 : 0.52)],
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

extension View {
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
    var showsOrbs = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let reach = max(w, h)
            ZStack {
                Rectangle().fill(theme.stage)
                Rectangle().fill(RadialGradient(colors: [theme.stageGlowA.opacity(0.85), .clear], center: .topLeading, startRadius: 0, endRadius: reach * 0.75))
                Rectangle().fill(RadialGradient(colors: [theme.stageGlowB.opacity(0.8), .clear], center: .bottomTrailing, startRadius: 0, endRadius: reach * 0.7))
                if showsOrbs {
                    let unit = min(w, h)
                    orb(theme.glowA, theme.stageGlowA, unit * 1.15).position(x: w * 0.12, y: h * 0.12)
                    orb(theme.glowB, theme.stageGlowB, unit * 1.3).position(x: w * 0.9, y: h * 0.88)
                    orb(theme.glowC, theme.stageGlowA, unit * 0.75).position(x: w * 0.82, y: h * 0.08)
                }
            }
        }
        .clipped()
        // Clipping hides the light outside the stage but leaves it clickable, over the sidebar.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func orb(_ bright: Color, _ deep: Color, _ size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(stops: [.init(color: bright.opacity(0.95), location: 0), .init(color: deep.opacity(0.75), location: 0.5), .init(color: deep.opacity(0), location: 1)],
                                 center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}
