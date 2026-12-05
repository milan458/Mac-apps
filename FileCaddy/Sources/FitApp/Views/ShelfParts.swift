import FitCore
import SwiftUI

/// Pieces shared by the Home, Tools and Files screens: tinted cards, little "result" windows,
/// badges, arrow buttons and section titles.

/// Soft vertical gradients in each kind's colour: pastel in light, deep and see-through in dark.
enum Tint {
    static func colors(_ category: ToolCategory, dark: Bool) -> [Color] {
        let pair: (UInt32, UInt32)
        switch (category, dark) {
        case (.video, false): pair = (0xFFEDE6, 0xFFC2A8)
        case (.audio, false): pair = (0xFFF5E3, 0xFFD796)
        case (.images, false): pair = (0xE5F3FF, 0xB2DBFF)
        case (.pdf, false): pair = (0xF2ECFF, 0xCBB8FF)
        case (.files, false): pair = (0xE2FAF5, 0xA8E9DD)
        case (.video, true): pair = (0x3A1C14, 0x6A2A17)
        case (.audio, true): pair = (0x3A2C12, 0x664612)
        case (.images, true): pair = (0x132A44, 0x174579)
        case (.pdf, true): pair = (0x261C47, 0x40287C)
        case (.files, true): pair = (0x0E3230, 0x125A52)
        }
        return [Color(hex: pair.0, alpha: dark ? 0.9 : 1), Color(hex: pair.1, alpha: dark ? 0.9 : 1)]
    }
}

private struct TintCard: ViewModifier {
    let category: ToolCategory
    let radius: CGFloat
    @Environment(\.appScheme) private var appScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = appScheme == .dark
        content
            .foregroundStyle(dark ? .white : Color(hex: 0x1B2428), dark ? .white.opacity(0.8) : Color(hex: 0x4A5560))
            .background(LinearGradient(colors: Tint.colors(category, dark: dark), startPoint: .top, endPoint: .bottom), in: shape)
            .clipShape(shape)
            .glassRim(shape)
            .environment(\.colorScheme, appScheme)
            .environment(\.surface, .card)
    }
}

extension View {
    /// A card on a soft gradient in the colour of a kind of file.
    func tintCard(_ category: ToolCategory, radius: CGFloat = 20) -> some View { modifier(TintCard(category: category, radius: radius)) }

    /// A quiet sheet of glass for rows and tiles: see-through, with a bright rim.
    func glassRow(radius: CGFloat = 16, highlighted: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.white.opacity(highlighted ? 0.2 : 0.1), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(highlighted ? 0.5 : 0.16), lineWidth: 1).allowsHitTesting(false))
    }
}

/// "Most used", "New", "On-device AI".
struct BadgePill: View {
    let badge: ToolBadge
    var small = false

    var body: some View {
        Text(badge.rawValue)
            .font(.system(size: small ? 10 : 11, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, small ? 6 : 8)
            .frame(height: small ? 17 : 20)
            .background(badge.color, in: Capsule())
    }
}

/// A little Mac window floating on a card: what the tool made, before and after, and a green check.
struct ResultWindow: View {
    let file: String
    let change: String
    let done: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 8, height: 8) }
            }
            .padding(.bottom, 2)
            Text(file).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Text(change).font(.system(size: 15, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Label(done, systemImage: "checkmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.dynamic(light: 0x15803D, dark: 0x4ADE80))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Color(hex: 0x22C55E, alpha: 0.16), in: Capsule())
                .padding(.top, 1)
        }
        .padding(12)
        .frame(width: 178, alignment: .leading)
        .modifier(ResultWindowSurface())
        .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        .accessibilityElement(children: .combine)
    }
}

/// The result window's own surface: solid, so it reads over the pictures it floats on.
private struct ResultWindowSurface: ViewModifier {
    @Environment(\.appScheme) private var appScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let dark = appScheme == .dark
        content
            .foregroundStyle(dark ? .white : Color(hex: 0x1B2428), dark ? .white.opacity(0.78) : Color(hex: 0x56626A))
            .background(dark ? Color(hex: 0x1E2427) : .white, in: shape)
            .glassRim(shape)
            .environment(\.colorScheme, appScheme)
            .environment(\.surface, .card)
    }
}

/// Dark filled button for tinted cards: "Open tool".
struct DarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .background(Color(hex: 0x10231C), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule())
    }
}

/// Round ‹ › buttons on the glass.
struct ArrowButton: View {
    let symbol: String
    let label: String
    var dark = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(dark ? Color(hex: 0x1B2428) : .white)
                .frame(width: 28, height: 28)
                .background(dark ? Color.black.opacity(0.07) : Color.white.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(dark ? Color.black.opacity(0.06) : .white.opacity(0.26)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// "Popular this week  What people run most  ……  See all 51".
struct ShelfTitle<Trailing: View>: View {
    let title: String
    var detail: String = ""
    var dot: Color?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if let dot {
                Circle().fill(dot).frame(width: 11, height: 11).overlay(Circle().strokeBorder(.white.opacity(0.5)))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            }
            Text(title).font(.system(size: 19, weight: .semibold)).lineLimit(1).fixedSize()
            if !detail.isEmpty {
                Text(detail).font(.system(size: 13)).foregroundStyle(.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: 28)
    }
}

/// "See all 12" on the glass.
struct SeeAllButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .fixedSize()
    }
}

/// A tool's drawn picture on a tinted card, running off its bottom-right corner.
struct OffEdgeIllustration: View {
    let toolID: String
    let width: CGFloat
    var tilt: Double = -6

    var body: some View {
        ToolIllustration(id: toolID, category: KindStyle.category(forTool: toolID))
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: width * 0.06, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: width * 0.06, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
            .rotationEffect(.degrees(tilt))
            .allowsHitTesting(false)
    }
}

/// Glass that takes files: a dashed edge, an arrow into a tray, and Choose Files.
struct DropZone: View {
    let title: String
    let detail: String
    let targeted: Bool
    let onChoose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 22, weight: .medium))
                .frame(width: 58, height: 58)
                .background(.white.opacity(0.18), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.3)))
                .padding(.bottom, 2)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 19, weight: .semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.system(size: 13)).foregroundStyle(.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Choose Files…", action: onChoose).buttonStyle(WhiteButtonStyle()).padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(targeted ? 0.22 : 0.08), in: shape)
        .overlay(shape.strokeBorder(.white.opacity(targeted ? 0.95 : 0.5), style: StrokeStyle(lineWidth: targeted ? 2 : 1.3, dash: [6, 5])))
        .contentShape(shape)
        .accessibilityElement(children: .contain)
    }
}
