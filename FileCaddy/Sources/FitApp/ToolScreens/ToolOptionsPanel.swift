import FitCore
import FitTools
import SwiftUI

/// The options area of a tool screen: a presets row, then the tool's own panel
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
                ResizeCropVideoPanel(workspace: workspace)
            case "trim", "video-to-gif":
                TimeRangePanel(workspace: workspace)
            default:
                GenericOptionsForm(options: workspace.options, fields: ToolForms.fields(for: workspace.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Named presets ("Discord 20 MB", "Web 1600") plus Reset. Segmented when there are a few,
/// a menu when there are many.
struct PresetBar: View {
    let workspace: ToolWorkspace

    var body: some View {
        let presets = workspace.tool.presetNames
        HStack(spacing: 10) {
            if !presets.isEmpty {
                Text("Presets").foregroundStyle(.secondary)
                if presets.count <= 5 {
                    Picker("Presets", selection: Binding<String>(
                        get: { workspace.options.presetName ?? "" },
                        set: { workspace.applyPreset($0) }
                    )) {
                        ForEach(presets, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                } else {
                    Menu(workspace.options.presetName ?? "Choose a preset") {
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
                    }
                    .fixedSize()
                }
            }
            Spacer(minLength: 0)
            Button("Reset") { workspace.resetOptions() }
                .help("Go back to the default settings for \(workspace.descriptor.name)")
        }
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
        VStack(alignment: .leading, spacing: 16) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    label("Goal")
                    Picker("Goal", selection: goal) {
                        Text("Fit under a size").tag(Goal.fit)
                        Text("Pick a quality").tag(Goal.quality)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                if goal.wrappedValue == .fit {
                    GridRow {
                        label("Send to")
                        VStack(alignment: .leading, spacing: 6) {
                            SizeTargetPicker(value: options.stringBinding("fitUnder", optional: true),
                                             targets: SizeTargets.video, allowNone: false)
                            Text("Each video comes out under the limit. Long videos drop to a lower resolution so they stay sharp.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    GridRow {
                        label("Strength")
                        HStack(spacing: 8) {
                            ForEach(Self.levels, id: \.id) { level in
                                qualityCard(level)
                            }
                        }
                    }
                }

                GridRow {
                    label("Options")
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Keep location and capture date", isOn: Binding(
                            get: { !options.bool("stripMetadata") },
                            set: { options.set("stripMetadata", .bool(!$0)) }
                        ))
                        .toggleStyle(.checkbox)
                        Toggle("Remove audio", isOn: options.boolBinding("removeAudio"))
                            .toggleStyle(.checkbox)
                    }
                }

                GridRow {
                    label("Encoder")
                    Text(encoderLine.isEmpty ? "\(codec.title) · checking…" : encoderLine)
                        .foregroundStyle(.secondary)
                }
            }

            DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                OptionsGrid(options: options, fields: ToolForms.fields(for: "compress-video").filter(\.advanced))
                    .padding(.top, 8)
            }
        }
        .task(id: codec) {
            let c = codec
            encoderLine = await Task.detached(priority: .utility) { EncoderInfo.detail(c) }.value
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(minWidth: 90, alignment: .trailing)
            .gridColumnAlignment(.trailing)
    }

    private func qualityCard(_ level: Level) -> some View {
        let selected = options.string("quality") == level.id
        return Button {
            options.set("quality", .string(level.id))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(level.name).fontWeight(.semibold)
                Text(level.detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 140, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.primary.opacity(0.16), lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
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
            HStack(alignment: .firstTextBaseline) {
                Text("Pick a strength").font(.headline)
                Spacer()
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], alignment: .leading, spacing: 12) {
                originalCard
                ForEach(PDFCompressionLevel.allCases, id: \.self) { level in
                    levelCard(level)
                }
            }

            if case .failed(let message) = preview {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Or fit under").foregroundStyle(.secondary)
                SizeTargetPicker(value: options.stringBinding("fitUnder"), targets: SizeTargets.pdf, allowNone: true)
            }

            DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                OptionsGrid(options: options, fields: ToolForms.fields(for: "compress-pdf").filter(\.advanced))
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

    private var originalCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Original").fontWeight(.semibold)
            Text(originalBytes.map(ByteSize.format) ?? "—")
                .font(.title2.weight(.semibold).monospacedDigit())
            Text("Untouched. Shown for comparison.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .accessibilityElement(children: .combine)
    }

    private func levelCard(_ level: PDFCompressionLevel) -> some View {
        let fitting = !options.string("fitUnder").isEmpty
        let selected = !fitting && options.string("level") == level.rawValue
        let bytes = size(of: level)
        return Button {
            options.set("level", .string(level.rawValue))
            options.set("fitUnder", .string(""))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(level.title).fontWeight(.semibold)
                    Spacer(minLength: 4)
                    if level == .medium {
                        Text("Recommended")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accent.opacity(0.15)))
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let bytes {
                        Text(ByteSize.format(bytes))
                            .font(.title2.weight(.semibold).monospacedDigit())
                        if let original = originalBytes, original > 0 {
                            if bytes < original {
                                Text(ByteSize.percentChange(from: original, to: bytes))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.green)
                            } else {
                                Text("Not smaller")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if preview == .measuring {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("—").font(.title2.weight(.semibold))
                    }
                }
                Text(Self.notes[level] ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.primary.opacity(0.16), lineWidth: selected ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
