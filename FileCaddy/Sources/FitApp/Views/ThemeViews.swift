import SwiftUI

/// The palette button in the sidebar: six theme swatches and Auto · Light · Dark.
struct ThemeButton: View {
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Label("Theme", systemImage: "paintpalette")
        }
        .buttonStyle(IconButtonStyle())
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
            Text("Theme").font(.headline)
            HStack(spacing: 10) {
                ForEach(AppThemeID.allCases) { theme in
                    ThemeSwatch(theme: theme, selected: store.theme == theme) { store.theme = theme }
                }
            }
            HStack {
                Text("Appearance").foregroundStyle(.secondary)
                Spacer()
                PillPicker(label: "Appearance", items: AppearanceMode.allCases.map { ($0, $0.title) }, selection: $store.appearance)
                    .frame(width: 200)
            }
            Divider()
            SettingsLink { Text("More theme settings…") }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(16)
        .frame(width: 380)
        .background(GlassBackdrop(dense: true))
        .tint(Theme.accent)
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
                            .foregroundStyle(Theme.onAccent)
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
                Text("The theme colours buttons, selections and charts, and tints the window. Meadow is the FileCaddy green. Each kind of file keeps its own colour: video coral, audio amber, images blue, PDF violet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show the theme button in the sidebar", isOn: $store.showsThemeButton)
            }
        }
        .settingsForm()
    }
}

/// A small preview of the app in a theme: sidebar, stage, settings and a button.
struct ThemeCard: View {
    let theme: AppThemeID
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach([26.0, 20, 24, 16], id: \.self) { w in
                            Capsule().fill(Color.primary.opacity(0.14)).frame(width: w, height: 5)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background(theme.panel, in: RoundedRectangle(cornerRadius: 5))
                    StageLight(theme: theme).clipShape(RoundedRectangle(cornerRadius: 5))
                        .overlay(Image(systemName: "tray.and.arrow.down").font(.system(size: 13)).foregroundStyle(.white.opacity(0.9)))
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3).fill(theme.field).frame(height: 11)
                        RoundedRectangle(cornerRadius: 3).fill(theme.field).frame(height: 11)
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 3).fill(theme.accent).frame(height: 11)
                    }
                    .padding(5)
                    .frame(width: 38)
                    .background(theme.panel, in: RoundedRectangle(cornerRadius: 5))
                }
                .padding(5)
                .frame(height: 84)
                .background(theme.ground)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? theme.accent : Theme.hairline, lineWidth: selected ? 2.5 : 1)
                )
                HStack(spacing: 6) {
                    Circle().fill(theme.gradient).frame(width: 11, height: 11)
                    Text(theme.name).fontWeight(.semibold)
                    if theme == .meadow { Text("Default").foregroundStyle(.secondary).font(.caption) }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.name) theme")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
