import FitCore
import FitTools
import SwiftUI

/// The settings pane of a tool screen: presets, then the tool's own panel
/// (custom for Compress Video and Compress PDF, a generated form for everything else).
public struct ToolOptionsPanel: View {
    let workspace: ToolWorkspace

    public init(workspace: ToolWorkspace) {
        self.workspace = workspace
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PresetBar(workspace: workspace)
            switch workspace.id {
            case "compress-video":
                CompressVideoPanel(options: workspace.options)
            case "compress-pdf":
                CompressPDFPanel(workspace: workspace)
            case "resize-crop-video":
                // The crop itself is drawn on the stage (CropEditor).
                GenericOptionsForm(options: workspace.options,
                                   fields: ToolForms.fields(for: workspace.id).filter { !CropEditor.optionKeys.contains($0.key) })
            default:
                GenericOptionsForm(options: workspace.options, fields: ToolForms.fields(for: workspace.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Named presets ("Discord 20 MB", "Web 1600"). Pills when they fit, a menu otherwise.
struct PresetBar: View {
    let workspace: ToolWorkspace

    var body: some View {
        let presets = workspace.tool.presetNames
        if !presets.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Preset").foregroundStyle(.quiet)
                if presets.count <= 3 {
                    ViewThatFits(in: .horizontal) {
                        PillPicker(label: "Preset", items: presets.map { ($0, $0) }, selection: Binding(
                            get: { workspace.options.presetName ?? "" },
                            set: { workspace.applyPreset($0) }
                        ))
                        menu(presets)
                    }
                } else {
                    menu(presets)
                }
            }
        }
    }

    private func menu(_ presets: [String]) -> some View {
        Menu {
            ForEach(presets, id: \.self) { name in
                Button {
                    workspace.applyPreset(name)
                } label: {
                    if workspace.options.presetName == name {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        } label: {
            MenuLabel(text: workspace.options.presetName ?? "Choose a preset")
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("Preset")
    }
}

// MARK: - Compress Video

/// Goal first: fit under a destination's limit, or pick a quality. Mirrors the mock.
struct CompressVideoPanel: View {
    let options: OptionsDocument

    enum Goal: String { case fit, quality }

    @State private var lastTarget = "discord"
    @State private var encoderLine = ""
    @State private var showAdvanced = false

    private var goal: Binding<Goal> {
        Binding(
            get: { options.string("fitUnder").isEmpty ? .quality : .fit },
            set: { newGoal in
                switch newGoal {
                case .fit: options.set("fitUnder", .string(lastTarget))
                case .quality:
                    let current = options.string("fitUnder")
                    if !current.isEmpty { lastTarget = current }
                    options.set("fitUnder", nil)
                }
            }
        )
    }

    private var codec: VideoCodec { VideoCodec(rawValue: options.string("codec")) ?? .h264 }

    struct Level: Hashable {
        let id: String
        let name: String
        let detail: String
    }

    private static let levels: [Level] = [
        Level(id: "light", name: "Light", detail: "Looks like the original"),
        Level(id: "balanced", name: "Balanced", detail: "Best for sharing"),
        Level(id: "strong", name: "Strong", detail: "Smallest, softer detail"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("Goal") {
                PillPicker(label: "Goal", items: [(.fit, "Fit a size"), (.quality, "Pick quality")], selection: goal)
            }

            if goal.wrappedValue == .fit {
                group("Send to") {
                    SizeTargetPicker(value: options.stringBinding("fitUnder", optional: true),
                                     targets: SizeTargets.video, allowNone: false)
                    Text("Each video comes out under the limit. Long videos drop to a lower resolution so they stay sharp.")
                        .font(.system(size: 12))
                        .foregroundStyle(.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                group("Strength") {
                    ForEach(Self.levels, id: \.id) { level in
                        Button {
                            options.set("quality", .string(level.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.name).font(.system(size: 15, weight: .semibold))
                                Text(level.detail).opacity(0.85)
                            }
                        }
                        .buttonStyle(OptionChipStyle(selected: options.string("quality") == level.id))
                        .accessibilityAddTraits(options.string("quality") == level.id ? .isSelected : [])
                    }
                }
            }

            VStack(spacing: 10) {
                Divider()
                SwitchRow(label: "Keep location and date", isOn: Binding(
                    get: { !options.bool("stripMetadata") },
                    set: { options.set("stripMetadata", .bool(!$0)) }
                ))
                Divider()
                SwitchRow(label: "Remove audio", isOn: options.boolBinding("removeAudio"))
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text("Encoder")
                    Spacer()
                    Text(encoderLine.isEmpty ? "Checking…" : encoderLine.plainText)
                        .foregroundStyle(.quiet)
                        .multilineTextAlignment(.trailing)
                }
            }

            DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                OptionsGrid(options: options, fields: ToolForms.fields(for: "compress-video").filter(\.advanced).map(\.basic))
                    .padding(.top, 8)
            }
        }
        .task(id: codec) {
            let c = codec
            encoderLine = await Task.detached(priority: .utility) { EncoderInfo.detail(c) }.value
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).foregroundStyle(.quiet)
            content()
        }
    }
}

private extension OptionField {
    /// The same field without its "advanced" mark, for showing inside an Advanced section that is already open.
    var basic: OptionField { OptionField(key, label, kind, help: help, visibleWhen: visibleWhen) }
}

// MARK: - Compress PDF

/// Original next to Light, Medium and Strong with sizes measured on the user's own file.
struct CompressPDFPanel: View {
    let workspace: ToolWorkspace

    struct Measured: Equatable {
        let level: PDFCompressionLevel
        let bytes: Int64
    }

    enum Preview: Equatable {
        case none
        case measuring
        case ready([Measured])
        case failed(String)
    }

    @State private var preview: Preview = .none
    @State private var showAdvanced = false

    private var options: OptionsDocument { workspace.options }
    private var file: URL? { workspace.files.first }
    private var password: String { options.string("password") }
    private var previewKey: String { (file?.path ?? "") + "|" + password }

    private static let notes: [PDFCompressionLevel: String] = [
        .light: "Photos re-saved as high-quality JPEG. Looks identical.",
        .medium: "Photos sized for screens. Best for email and uploads.",
        .strong: "Scanned pages become 110 DPI images. Text pages stay text.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Strength").foregroundStyle(.quiet)
                if let originalBytes {
                    HStack {
                        Text("Original")
                        Spacer()
                        Text(ByteSize.format(originalBytes)).fontWeight(.semibold).monospacedDigit()
                    }
                }
                ForEach(PDFCompressionLevel.allCases, id: \.self) { level in
                    levelCard(level)
                }
                if !caption.isEmpty {
                    Text(caption).font(.system(size: 12)).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }

            if case .failed(let message) = preview {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.quiet)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Or fit under").foregroundStyle(.quiet)
                SizeTargetPicker(value: options.stringBinding("fitUnder"), targets: SizeTargets.pdf, allowNone: true)
            }

            DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                OptionsGrid(options: options, fields: ToolForms.fields(for: "compress-pdf").filter(\.advanced).map(\.basic))
                    .padding(.top, 8)
            }
        }
        .task(id: previewKey) { await measure() }
    }

    private var caption: String {
        switch preview {
        case .none: return file == nil ? "Add a PDF to see real sizes for each strength." : ""
        case .measuring: return "Measuring each strength on your file…"
        case .ready: return "Sizes are real: each strength was run on your file."
        case .failed: return ""
        }
    }

    private func measure() async {
        guard let file else {
            preview = .none
            return
        }
        preview = .measuring
        do {
            let sizes = try await CompressPDFTool.previewSizes(for: file, password: password.isEmpty ? nil : password)
            if Task.isCancelled { return }
            preview = .ready(sizes.map { Measured(level: $0.level, bytes: $0.bytes) })
        } catch {
            if Task.isCancelled { return }
            preview = .failed(ToolFailure.from(error).description)
        }
    }

    private var originalBytes: Int64? { file.map(ByteSize.of) }

    private func size(of level: PDFCompressionLevel) -> Int64? {
        if case .ready(let list) = preview { return list.first { $0.level == level }?.bytes }
        return nil
    }

    private func levelCard(_ level: PDFCompressionLevel) -> some View {
        let fitting = !options.string("fitUnder").isEmpty
        let selected = !fitting && options.string("level") == level.rawValue
        let bytes = size(of: level)
        return Button {
            options.set("level", .string(level.rawValue))
            options.set("fitUnder", .string(""))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(level.title).font(.system(size: 15, weight: .semibold))
                    if level == .medium { Text("Recommended").font(.caption).opacity(0.85) }
                    Spacer(minLength: 4)
                    if let bytes {
                        Text(ByteSize.format(bytes)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    } else if preview == .measuring {
                        ProgressView().controlSize(.small)
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.notes[level] ?? "").font(.system(size: 12)).opacity(0.85).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let bytes, let original = originalBytes, original > 0 {
                        Text(bytes < original ? ByteSize.percentChange(from: original, to: bytes) : "Not smaller")
                            .font(.caption.weight(.semibold))
                            .fixedSize()
                    }
                }
            }
        }
        .buttonStyle(OptionChipStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
