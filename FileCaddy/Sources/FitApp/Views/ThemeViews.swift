import SwiftUI

/// The palette button in the top bar: six theme swatches and Auto · Light · Dark.
struct ThemeToolbarButton: View {
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Label("Theme", systemImage: "paintpalette")
        }
        .help("Theme")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            ThemePopover()
        }
    }
}

struct ThemePopover: View {
    var body: some View {
        @Bindable var store = ThemeStore.shared
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Theme").font(.headline)
                Text("changes the accent everywhere").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                ForEach(AppThemeID.allCases) { theme in
                    ThemeSwatch(theme: theme, selected: store.theme == theme) { store.theme = theme }
                }
            }
            HStack {
                Text("Appearance").foregroundStyle(.secondary)
                Spacer()
                Picker("Appearance", selection: $store.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Divider()
            SettingsLink { Text("More theme settings…") }
                .buttonStyle(.link)
        }
        .padding(16)
        .frame(width: 360)
    }
}

/// A round swatch with the theme's gradient and its name underneath.
struct ThemeSwatch: View {
    let theme: AppThemeID
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(theme.gradient)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? theme.accent : .clear, lineWidth: 2))
                Text(theme.name)
                    .font(.caption)
                    .fontWeight(selected ? .semibold : .regular)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.name) theme")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Settings › Themes.
struct ThemeSettings: View {
    var body: some View {
        @Bindable var store = ThemeStore.shared
        Form {
            Section {
                Picker("Appearance", selection: $store.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Auto follows your Mac. Every theme has a light and a dark version.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Theme") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 16) {
                    ForEach(AppThemeID.allCases) { theme in
                        ThemeCard(theme: theme, selected: store.theme == theme) { store.theme = theme }
                    }
                }
                .padding(.vertical, 6)
                Text("The theme colours buttons, selections, charts and the top bar. Meadow is the FileCaddy green. Each kind of file keeps its own colour: video coral, audio amber, images blue, PDF violet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show the theme button in the top bar", isOn: $store.showsThemeButton)
            }
        }
        .formStyle(.grouped)
        .padding(.vertical, 8)
    }
}

/// A small preview of the app in a theme: top bar, a bar chart with the accent bar, a button.
struct ThemeCard: View {
    let theme: AppThemeID
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        Capsule().fill(Color.primary.opacity(0.1)).frame(width: 46, height: 8)
                        Spacer()
                        Capsule().fill(theme.gradient).frame(width: 26, height: 8)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.03))
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach([0.3, 0.55, 0.4, 0.7], id: \.self) { h in
                            RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.1)).frame(height: 44 * h)
                        }
                        RoundedRectangle(cornerRadius: 2).fill(theme.gradient).frame(height: 44)
                    }
                    .frame(height: 44, alignment: .bottom)
                    .padding(10)
                }
                .background(Theme.card)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? theme.accent : Theme.hairline, lineWidth: selected ? 2.5 : 1)
                )
                HStack(spacing: 6) {
                    Circle().fill(theme.gradient).frame(width: 11, height: 11)
                    Text(theme.name).fontWeight(.semibold)
                    if theme == .meadow { Text("· Default").foregroundStyle(.secondary).font(.caption) }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.name) theme")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
