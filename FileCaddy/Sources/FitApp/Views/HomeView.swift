import FitCore
import FitTools
import SwiftUI

/// Home: a place to drop files above the latest files and the month's savings, then the tools used
/// most. On the right, the "make it fit" limits and quick jobs.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    private let fitCards: [(target: SizeTarget, toolID: String, kinds: String)] = [
        (SizeTargets.discord, "compress-video", "Video"),
        (SizeTargets.whatsapp, "compress-video", "Video"),
        (SizeTargets.email, "compress-video", "Video or PDF"),
        (SizeTargets.claude, "compress-pdf", "PDF"),
    ]

    var body: some View {
        Workbench {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    StageDrop(title: "Drop files or a folder",
                              detail: "FileCaddy picks the right tool. Nothing leaves your Mac.",
                              targeted: targeted) {
                        let urls = OpenPanel.chooseFiles()
                        if !urls.isEmpty { model.receive(urls) }
                    }
                }
                .frame(minHeight: 200, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
                .glassRim(RoundedRectangle(cornerRadius: Theme.paneRadius, style: .continuous))
                .dropDestination(for: URL.self) { urls, _ in
                    guard !urls.isEmpty else { return false }
                    model.receive(urls)
                    return true
                } isTargeted: { targeted = $0 }

                RunningStrip()
                HStack(spacing: Theme.gap) {
                    LatestFiles()
                    MonthSummary()
                        .padding(18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .pane()
                }
                .frame(minHeight: 196, maxHeight: .infinity)
                suggested
            }
        } side: {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Make it fit").font(.system(size: 18, weight: .semibold))
                    Text("Drop a file on a limit. It comes out under that size.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 2)
                    ForEach(fitCards, id: \.target.id) { card in
                        FitUnderCard(target: card.target, kinds: card.kinds) {
                            model.openFitUnder(card.target, toolID: card.toolID)
                        } onDrop: { urls in
                            model.fitUnder(card.target, files: urls)
                        }
                    }
                    LicenseBox().padding(.top, 6)
                    quickJobs.padding(.top, 10)
                }
                .padding(18)
            }
            .scrollIndicators(.never)
        }
        .navigationTitle("Home")
    }

    /// Everyday jobs that don't need a size, under the limits.
    private var quickJobs: some View {
        let all = ToolCardItem.all
        let items = ["heic-to-jpg", "merge-pdfs", "remove-background", "trim", "extract-text", "sign-pdf"]
            .compactMap { id in all.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Quick jobs").font(.system(size: 15, weight: .semibold)).padding(.bottom, 4)
            ForEach(items) { QuickJobRow(item: $0) }
        }
    }

    /// Favourite and recent tools first, then the most common jobs.
    private var suggestedItems: [ToolCardItem] {
        let all = ToolCardItem.all
        var seen = Set<String>()
        let ids = model.preferences.recents + ["compress-video", "convert-images", "compress-pdf", "remove-background"]
        return ids.compactMap { id in all.first { $0.id == id } }.filter { seen.insert($0.id).inserted }.prefix(4).map { $0 }
    }

    private var suggested: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tools you may want").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("See all \(ToolCardItem.all.count)") {
                    model.toolFilter = nil
                    model.route = .tools
                }
                .buttonStyle(LinkButtonStyle())
            }
            .padding(.horizontal, 6)
            ViewThatFits(in: .horizontal) {
                cards(suggestedItems)
                cards(Array(suggestedItems.prefix(3)))
            }
        }
    }

    private func cards(_ items: [ToolCardItem]) -> some View {
        HStack(spacing: 10) {
            ForEach(items) { ToolCard(item: $0, compact: true).frame(minWidth: 158, maxWidth: .infinity) }
        }
    }
}

/// One line that opens a tool. Files dropped on it open there.
private struct QuickJobRow: View {
    @Environment(AppModel.self) private var model
    let item: ToolCardItem
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button { model.open(item.id) } label: {
            HStack(spacing: 10) {
                KindIcon(symbol: ToolIcon.symbol(for: item.id), category: item.category, size: 26)
                Text(item.name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 38)
            .background(targeted ? Theme.mint : Color.primary.opacity(hovering ? 0.06 : 0), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(item.id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .padding(.horizontal, -8)
    }
}

/// The newest files FileCaddy made, with how much smaller they got.
private struct LatestFiles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let entries = model.history.entries
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Latest files").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer()
                if !entries.isEmpty {
                    Button("See all") { model.route = .files }.buttonStyle(LinkButtonStyle())
                }
            }
            if entries.isEmpty {
                Text("Files you make show up here, with how much space you saved.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // As many rows as there's room for.
                ViewThatFits(in: .vertical) {
                    ForEach([5, 4, 3, 2, 1], id: \.self) { count in
                        VStack(spacing: 2) { ForEach(entries.prefix(count)) { row($0) } }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pane()
    }

    private func row(_ entry: HistoryEntry) -> some View {
        Button {
            model.selectedEntry = entry.id
            model.route = .files
        } label: {
            // The badge gives way before the name and sizes do.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    label(entry)
                    if !entry.skipped, entry.outputBytes > 0, entry.outputBytes < entry.inputBytes {
                        SavingsBadge(before: entry.inputBytes, after: entry.outputBytes).fixedSize()
                    }
                }
                label(entry)
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func label(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 10) {
            if let url = entry.primaryURL { FileThumbnail(url: url, size: CGSize(width: 48, height: 34)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(SizeText.change(entry)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(minWidth: 0, idealWidth: 130, maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// What's working right now, at most two rows. Nothing at all when idle.
private struct RunningStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let active = model.jobs.activeItems
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Working now").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(active.count == 1 ? "1 file" : "\(active.count) files").foregroundStyle(.secondary)
                }
                ForEach(Array(active.prefix(2).enumerated()), id: \.offset) { _, pair in
                    Button { model.route = .tool(pair.session.tool.id) } label: {
                        HStack(spacing: 10) {
                            KindIcon(symbol: ToolIcon.symbol(for: pair.session.tool.id),
                                     category: pair.session.tool.categories.first ?? .files, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(pair.item.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                                Text(pair.session.tool.name).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ProgressView(value: pair.item.progress).frame(width: 140).tint(Theme.accent)
                            Text("\(Int(pair.item.progress * 100))%").monospacedDigit().fontWeight(.semibold)
                                .frame(width: 40, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .pane()
        }
    }
}

/// Space saved this month, with the weekly trend and the mix of files once there's enough to show.
private struct MonthSummary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let saved = model.history.savedBytes(since: monthStart)
        let files = model.history.entries(since: monthStart).count
        let average = model.history.averageSaving(since: monthStart)
        let weeks = model.history.weeks(12)
        let mix = model.history.mix(since: monthStart)
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved this month").foregroundStyle(.secondary)
            if files == 0 {
                Text("Nothing yet. Your savings add up here.").foregroundStyle(.secondary)
            } else {
                BigNumber(text: ByteSize.format(saved), size: 48)
                HStack(alignment: .top, spacing: 26) {
                    stat("\(files)", files == 1 ? "file" : "files")
                    if let average { stat("\(Int((average * 100).rounded()))%", "smaller on average") }
                }
                if weeks.filter({ $0.savedBytes > 0 }).count > 1 { weekBars(weeks) }
                if mix.count > 1 { mixBar(mix) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func weekBars(_ weeks: [FileHistory.Week]) -> some View {
        let top = max(1, weeks.map(\.savedBytes).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                RoundedRectangle(cornerRadius: 3)
                    .fill(index == weeks.count - 1 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.16)))
                    .frame(height: max(4, 42 * Double(week.savedBytes) / Double(top)))
                    .help("Week of \(week.start.formatted(.dateTime.day().month())): \(ByteSize.format(week.savedBytes)) saved")
            }
        }
        .frame(height: 42, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Space saved per week, last 12 weeks. This week \(ByteSize.format(weeks.last?.savedBytes ?? 0)).")
    }

    private func mixBar(_ mix: [(category: ToolCategory, count: Int)]) -> some View {
        let total = mix.reduce(0) { $0 + $1.count }
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(mix, id: \.category) { part in
                        RoundedRectangle(cornerRadius: 3).fill(KindStyle.color(part.category))
                            .frame(width: max(4, (geo.size.width - CGFloat(mix.count - 1) * 2) * CGFloat(part.count) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 8)
            ChipFlowLayout(spacing: 10) {
                ForEach(mix, id: \.category) { part in
                    HStack(spacing: 5) {
                        Circle().fill(KindStyle.color(part.category)).frame(width: 7, height: 7)
                        Text("\(part.category.title) \(part.count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        }
    }
}

/// A "Discord 20 MB" target: click to open the tool with that target, or drop files on it.
struct FitUnderCard: View {
    let target: SizeTarget
    let kinds: String
    let onOpen: () -> Void
    let onDrop: ([URL]) -> Void
    @State private var targeted = false
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: onOpen) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.name).font(.system(size: 15, weight: .semibold))
                    Text(kinds).foregroundStyle(.secondary)
                }
                Spacer()
                Text(ByteSize.format(target.bytes))
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .background(targeted ? Theme.mint : Theme.field, in: shape)
            .glassRim(shape)
            .overlay(shape.strokeBorder(targeted || hovering ? Theme.accent : .clear, lineWidth: targeted ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            onDrop(urls)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("Fit under \(target.name), \(ByteSize.format(target.bytes))")
        .accessibilityHint("Opens the compress tool with this size limit. You can also drop files here.")
    }
}

/// Shown until FileCaddy is activated. Never modal.
struct LicenseBox: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        if !model.license.isLicensed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Not activated").fontWeight(.semibold)
                Text("Every tool needs a licence: $19 once, no subscription, 3-day refund. Already bought it? Enter your key.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button("Buy for $19") { openURL(Links.buy) }.buttonStyle(PrimaryButtonStyle())
                    Button("I Have a Key") { model.showingPurchase = true }.buttonStyle(LinkButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tile(padding: 14)
        }
    }
}
