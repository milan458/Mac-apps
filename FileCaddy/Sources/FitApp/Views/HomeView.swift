import FitCore
import FitTools
import SwiftUI

/// Home: a place to drop files beside what's been saved this month, then common jobs. On the right,
/// the "make it fit" limits, the favourites and the newest files.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    private let fitCards: [(target: SizeTarget, toolID: String, kinds: String)] = [
        (SizeTargets.discord, "compress-video", "Video"),
        (SizeTargets.whatsapp, "compress-video", "Video"),
        (SizeTargets.email, "compress-video", "Video or PDF"),
        (SizeTargets.claude, "compress-pdf", "PDF"),
    ]

    private static let jobs = ["compress-video", "convert-images", "merge-pdfs", "remove-background",
                               "heic-to-jpg", "trim", "extract-text", "transcribe", "compress-pdf", "sign-pdf"]

    var body: some View {
        Workbench {
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 12) {
                    ScreenHeading(title: "Make a file smaller", detail: "Nothing leaves your Mac.")
                    RunningStrip()
                    HStack(spacing: 14) {
                        StageDrop(title: "Drop files or a folder", detail: "FileCaddy picks the right tool.", targeted: targeted) {
                            let urls = OpenPanel.chooseFiles()
                            if !urls.isEmpty { model.receive(urls) }
                        }
                        .dropDestination(for: URL.self) { urls, _ in
                            guard !urls.isEmpty else { return false }
                            model.receive(urls)
                            return true
                        } isTargeted: { targeted = $0 }
                        .frame(width: max(0, (geo.size.width - 14) * 0.575))
                        MonthSummary()
                    }
                    .frame(minHeight: 120, maxHeight: .infinity)
                    jobGrid(geo.size)
                }
            }
        } side: {
            SidePanel {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Make it fit").font(.system(size: 18, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(fitCards, id: \.target.id) { card in
                            FitUnderCard(target: card.target, kinds: card.kinds) {
                                model.openFitUnder(card.target, toolID: card.toolID)
                            } onDrop: { urls in
                                model.fitUnder(card.target, files: urls)
                            }
                        }
                    }
                }
                LicenseBox()
                FavouritesPanel()
            }
        }
        .navigationTitle("Home")
    }

    /// Two rows of four; one row when the window isn't tall enough for two.
    @ViewBuilder
    private func jobGrid(_ size: CGSize) -> some View {
        let all = ToolCardItem.all
        let items = Self.jobs.compactMap { id in all.first { $0.id == id } }
        let columns = size.width > 1080 ? 5 : 4
        let cardWidth = (size.width - CGFloat(columns - 1) * 12) / CGFloat(columns)
        let cardHeight = (cardWidth - 14) * 140 / 260 + ToolCard.labelHeight + 7
        let left = size.height - ScreenHeading.height - 12 - (model.jobs.activeItems.isEmpty ? 0 : 130)
        let rows = left - 36 - cardHeight * 2 - 12 >= 190 ? 2 : 1
        HStack {
            Text("Start a job").font(.system(size: 18, weight: .semibold))
            Spacer()
            Button("See all \(all.count)") {
                model.toolFilter = nil
                model.route = .tools
            }
            .buttonStyle(.plain)
            .fontWeight(.medium)
        }
        .frame(height: 24)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
            ForEach(items.prefix(columns * rows)) { ToolCard(item: $0) }
        }
        .fixedSize(horizontal: false, vertical: true)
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
                    Text(active.count == 1 ? "1 file" : "\(active.count) files").foregroundStyle(.quiet)
                }
                ForEach(Array(active.prefix(2).enumerated()), id: \.offset) { _, pair in
                    Button { model.route = .tool(pair.session.tool.id) } label: {
                        HStack(spacing: 10) {
                            KindIcon(symbol: ToolIcon.symbol(for: pair.session.tool.id),
                                     category: pair.session.tool.categories.first ?? .files, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(pair.item.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                                Text(pair.session.tool.name).font(.caption).foregroundStyle(.quiet)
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

/// Space saved this month, day by day, and the newest files that got smaller.
private struct MonthSummary: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let entries = model.history.entries(since: monthStart)
        let shrunk = entries.filter { !$0.skipped && $0.outputBytes > 0 && $0.outputBytes < $0.inputBytes }
        VStack(alignment: .leading, spacing: 6) {
            Text("Saved this month").font(.system(size: 14, weight: .medium)).foregroundStyle(.quiet)
            if entries.isEmpty {
                BigNumber(text: "0 MB", size: 48)
                ViewThatFits(in: .vertical) {
                    chart
                    Color.clear
                }
                Text("Your savings add up here.").foregroundStyle(.quiet).lineLimit(2)
            } else {
                BigNumber(text: ByteSize.format(model.history.savedBytes(since: monthStart)), size: 52)
                // The chart takes the height left over; as many files as there's room for below it.
                ViewThatFits(in: .vertical) {
                    ForEach([3, 2, 1, 0], id: \.self) { count in
                        VStack(alignment: .leading, spacing: 8) {
                            chart
                            ForEach(shrunk.prefix(count)) { row($0) }
                            if count > 0 && !shrunk.isEmpty {
                                Text("A file's bar shows how much of it is left.").font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.75)
                            }
                        }
                    }
                    Color.clear // no room even for the chart
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    private var chart: some View {
        MonthChart(days: model.history.daysOfMonth())
            .frame(minHeight: MonthChart.minHeight, maxHeight: .infinity)
            .padding(.vertical, 6)
    }

    private func row(_ entry: HistoryEntry) -> some View {
        Button {
            model.selectedEntry = entry.id
            model.route = .files
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Text(entry.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(SizeText.change(entry)).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).fixedSize()
                }
                GeometryReader { geo in
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(Theme.accent)
                        .frame(width: max(6, geo.size.width * Double(entry.outputBytes) / Double(max(1, entry.inputBytes))))
                }
                .frame(height: 7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A bar for each day of the month on a faint full-height track. Point at a day to see what it saved.
private struct MonthChart: View {
    static let minHeight: CGFloat = 74
    let days: [FileHistory.Day]
    @State private var hovered: Date?

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let best = days.max { $0.savedBytes < $1.savedBytes }
        let top = max(1, best?.savedBytes ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            Text(caption(best)).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1).minimumScaleFactor(0.75)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    GeometryReader { geo in
                        let width = max(2, min(10, geo.size.width * 0.62))
                        let height = day.savedBytes > 0 ? max(width, geo.size.height * Double(day.savedBytes) / Double(top)) : 0
                        ZStack(alignment: .bottom) {
                            Capsule().fill(Color.primary.opacity(day.start > today ? 0.06 : 0.13))
                            Capsule().fill(Theme.accent)
                                .frame(height: height)
                                .opacity(hovered == nil || hovered == day.start ? 1 : 0.5)
                        }
                        .frame(width: width)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .onHover { inside in
                        if inside { hovered = day.start } else if hovered == day.start { hovered = nil }
                    }
                }
            }
            .frame(minHeight: 30, maxHeight: .infinity)
            HStack {
                Text(label(days.first))
                Spacer(minLength: 0)
                Text(label(days.last))
            }
            .font(.system(size: 11)).foregroundStyle(.quiet).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Space saved each day this month")
        .accessibilityValue(caption(best))
    }

    private func label(_ day: FileHistory.Day?) -> String {
        day?.start.formatted(.dateTime.day().month(.abbreviated)) ?? ""
    }

    private func caption(_ best: FileHistory.Day?) -> String {
        if let day = days.first(where: { $0.start == hovered }) {
            return "\(label(day)): \(day.savedBytes > 0 ? ByteSize.format(day.savedBytes) + " saved" : "nothing saved")"
        }
        guard let best, best.savedBytes > 0 else { return "Each bar is a day." }
        return "Best day: \(label(best)), \(ByteSize.format(best.savedBytes)) saved"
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
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 1) {
                Text(target.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(kinds).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
                Text(ByteSize.format(target.bytes))
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .padding(.top, 6)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .overlay(shape.strokeBorder(targeted || hovering ? Theme.accent : .clear, lineWidth: targeted ? 2.5 : 1.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            onDrop(urls)
            return true
        } isTargeted: { targeted = $0 }
        .help("Make a file fit under \(ByteSize.format(target.bytes))")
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
                Text("Every tool needs a licence: $19 once, no subscription, 7-day refund. Already bought it? Enter your key.")
                    .foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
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
