import Charts
import FitCore
import FitTools
import SwiftUI

/// Home: today in one line, three totals, space saved per week, what's running, what you made,
/// and on the right the "make it fit" drop targets and the next tool drop.
struct HomeView: View {
    @Environment(AppModel.self) private var model

    private let fitCards: [(target: SizeTarget, toolID: String, kinds: String)] = [
        (SizeTargets.discord, "compress-video", "Video"),
        (SizeTargets.whatsapp, "compress-video", "Video"),
        (SizeTargets.email, "compress-video", "Video or PDF"),
        (SizeTargets.claude, "compress-pdf", "PDF"),
    ]

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 18) {
                    if model.history.entries.isEmpty && model.jobs.sessions.isEmpty {
                        WelcomeDropZone()
                    } else {
                        TodayLine()
                    }
                    StatCards()
                    WeeklyChartCard()
                    HStack(alignment: .top, spacing: 14) {
                        RunningCard()
                        MixCard()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 14) {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 9) {
                                AccentIcon(symbol: "arrow.down.right.and.arrow.up.left", size: 24)
                                Text("Make it fit").font(.headline)
                            }
                            Text("Drop a video or PDF on a limit to compress it straight to that size.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(fitCards, id: \.target.id) { card in
                                FitUnderCard(target: card.target, kinds: card.kinds) {
                                    model.openFitUnder(card.target, toolID: card.toolID)
                                } onDrop: { urls in
                                    model.fitUnder(card.target, files: urls)
                                }
                            }
                        }
                    }
                    NextDropCard()
                    LicenseBox()
                }
                .frame(width: 320)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 1400, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Home")
    }
}

/// White card with a hairline border, the building block of Home.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
    }
}

// MARK: - Today

/// "Today [2 running] [9 done] [1 already optimised] and 1.1 GB saved."
private struct TodayLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let entries = model.history.entries(since: today)
        let done = entries.filter { !$0.skipped }.count
        let kept = entries.filter(\.skipped).count
        let running = model.jobs.activeItems.count
        let saved = model.history.savedBytes(since: today)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Today").font(.system(size: 19, weight: .semibold))
                if running > 0 { chip("\(running) running", symbol: "clock", tint: Color(hex: 0xB45309), bg: Color(hex: 0xEE8B00, alpha: 0.13)) }
                chip("\(done) done", symbol: "checkmark", tint: Theme.accent, bg: Theme.mint)
                if kept > 0 { chip("\(kept) already optimised", symbol: "equal", tint: .secondary, bg: Color.primary.opacity(0.06)) }
                if saved > 0 {
                    Text("and").font(.system(size: 19, weight: .semibold))
                    Text(ByteSize.format(saved))
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                    Text("saved.").font(.system(size: 19, weight: .semibold))
                }
            }
            Text("\(UpcomingTools.next.count) new tools land on \(UpcomingTools.dropDate), included in your licence.")
                .foregroundStyle(.secondary)
        }
    }

    private func chip(_ text: String, symbol: String, tint: Color, bg: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(text).font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(bg, in: Capsule())
    }
}

/// First run: nothing made yet, so Home is a drop zone.
private struct WelcomeDropZone: View {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 10) {
            AccentIcon(symbol: "tray.and.arrow.down", size: 44)
            Text("Drop files or a folder").font(.title2.weight(.semibold))
            Text("Videos, images, PDFs and audio. FileCaddy suggests the right tool. Nothing leaves your Mac.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            HStack(spacing: 10) {
                Button("Choose Files…") {
                    let urls = OpenPanel.chooseFiles()
                    if !urls.isEmpty { model.receive(urls) }
                }
                .buttonStyle(.borderedProminent)
                Button("Browse Tools") { model.route = .tools }
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .padding(20)
        .background(targeted ? Theme.mint : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.accent.opacity(targeted ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 2, dash: [7, 5])))
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.receive(urls)
            return true
        } isTargeted: { targeted = $0 }
    }
}

// MARK: - Totals

private struct StatCards: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let lastMonthStart = Calendar.current.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let saved = model.history.savedBytes(since: monthStart)
        let lastSaved = model.history.entries.filter { $0.date >= lastMonthStart && $0.date < monthStart }.reduce(Int64(0)) { $0 + $1.savedBytes }
        let files = model.history.entries(since: monthStart).count
        let average = model.history.averageSaving(since: monthStart)
        HStack(spacing: 12) {
            stat("Saved this month", ByteSize.format(saved), symbol: "arrow.down.to.line", accent: true,
                 delta: lastSaved > 0 ? change(Double(saved), Double(lastSaved)) : nil)
            stat("Files made", "\(files)", symbol: "doc.on.doc", accent: false, delta: nil)
            stat("Average saving", average.map { "\(Int(($0 * 100).rounded()))%" } ?? "—", symbol: "checkmark", accent: true, delta: nil)
        }
    }

    private func change(_ now: Double, _ before: Double) -> String {
        let pct = Int(((now - before) / before * 100).rounded())
        return pct >= 0 ? "+\(pct)% vs last month" : "\(pct)% vs last month"
    }

    private func stat(_ title: String, _ value: String, symbol: String, accent: Bool, delta: String?) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    if accent { AccentIcon(symbol: symbol, size: 24) } else { KindIcon(symbol: symbol, category: .files, size: 24).saturation(0) }
                    Text(title).fontWeight(.semibold)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(value).font(.system(size: 30, weight: .heavy, design: .rounded)).monospacedDigit()
                    if let delta {
                        Text(delta).font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.mint, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }
}

// MARK: - Weekly chart

private struct WeeklyChartCard: View {
    @Environment(AppModel.self) private var model
    @State private var showFiles = false

    var body: some View {
        let weeks = model.history.weeks(12)
        let total = weeks.reduce(Int64(0)) { $0 + $1.savedBytes }
        let fileTotal = weeks.reduce(0) { $0 + $1.files }
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(showFiles ? "Files made per week" : "Space saved per week").font(.headline)
                    Text("· last 12 weeks").foregroundStyle(.secondary)
                    Spacer()
                    Picker("Measure", selection: $showFiles) {
                        Text("Saved").tag(false)
                        Text("Files").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Text(showFiles ? "\(fileTotal) files" : "\(ByteSize.format(total)) in total")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                if (showFiles ? fileTotal : Int(total)) == 0 {
                    Text("Your weekly savings show up here once you've made a few files.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    Chart(Array(weeks.enumerated()), id: \.element.id) { index, week in
                        let isNow = index == weeks.count - 1
                        let value = showFiles ? Double(week.files) : Double(week.savedBytes) / Double(ByteSize.mb)
                        BarMark(x: .value("Week", label(week.start, isNow: isNow)), y: .value(showFiles ? "Files" : "MB", value))
                            .foregroundStyle(isNow ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.primary.opacity(0.1)))
                            .cornerRadius(6)
                            .annotation(position: .top) {
                                if isNow && value > 0 {
                                    Text(showFiles ? "\(week.files) files" : ByteSize.format(week.savedBytes))
                                        .font(.caption.weight(.bold)).monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 210)
                }
            }
        }
    }

    private func label(_ date: Date, isNow: Bool) -> String {
        isNow ? "This week" : date.formatted(.dateTime.day().month(.abbreviated))
    }
}

// MARK: - Running and mix

private struct RunningCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let active = Array(model.jobs.activeItems.prefix(4))
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Running now").font(.headline)
                    Spacer()
                    if !active.isEmpty { Text("\(model.jobs.activeItems.count) in progress").foregroundStyle(.secondary) }
                }
                if active.isEmpty {
                    Text("Nothing running. Drop files on a tool to start.").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(active.enumerated()), id: \.offset) { _, pair in
                        let category = pair.session.tool.categories.first ?? .files
                        HStack(spacing: 10) {
                            KindIcon(symbol: ToolIcon.symbol(for: pair.session.tool.id), category: category, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(pair.item.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                                Text(pair.session.tool.name).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ProgressView(value: pair.item.progress).frame(width: 110)
                            Text("\(Int(pair.item.progress * 100))%").font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { model.route = .tool(pair.session.tool.id) }
                    }
                }
            }
        }
    }
}

private struct MixCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let mix = model.history.mix(since: monthStart)
        let total = mix.reduce(0) { $0 + $1.count }
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("What you made this month").font(.headline)
                    Spacer()
                    Text("\(total) files").foregroundStyle(.secondary).monospacedDigit()
                }
                if total == 0 {
                    Text("A colour per kind of file shows up here.").foregroundStyle(.secondary)
                } else {
                    GeometryReader { geo in
                        HStack(spacing: 3) {
                            ForEach(mix, id: \.category) { part in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(KindStyle.color(part.category))
                                    .frame(width: max(4, (geo.size.width - CGFloat(mix.count - 1) * 3) * CGFloat(part.count) / CGFloat(total)))
                            }
                        }
                    }
                    .frame(height: 12)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(mix, id: \.category) { part in
                            HStack(spacing: 7) {
                                RoundedRectangle(cornerRadius: 3).fill(KindStyle.color(part.category)).frame(width: 9, height: 9)
                                Text(part.category.title)
                                Spacer()
                                Text("\(part.count)").foregroundStyle(.secondary).monospacedDigit()
                            }
                            .font(.callout)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Right column

private struct NextDropCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Next drop · \(UpcomingTools.dropDate)").font(.headline)
                    Spacer()
                    Button("See tools") { model.route = .tools }.buttonStyle(.link)
                }
                ForEach(UpcomingTools.next, id: \.name) { tool in
                    HStack(spacing: 9) {
                        KindIcon(symbol: ToolIcon.symbol(for: tool.category), category: tool.category, size: 20)
                        Text(tool.name)
                    }
                }
                Text("Arrives in the normal update. Nothing to buy.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A "Discord · 20 MB" target: click to open the tool with that target, or drop files on it.
struct FitUnderCard: View {
    let target: SizeTarget
    let kinds: String
    let onOpen: () -> Void
    let onDrop: ([URL]) -> Void
    @State private var targeted = false

    var body: some View {
        Button(action: onOpen) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(target.name).fontWeight(.semibold)
                    Text(kinds).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(ByteSize.format(target.bytes))
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(targeted ? Theme.mint : Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(targeted ? Theme.accent : Color.secondary.opacity(0.4),
                                  style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [5, 4]))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            onDrop(urls)
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("Fit under \(target.name), \(ByteSize.format(target.bytes))")
        .accessibilityHint("Opens the compress tool with this size limit. You can also drop files here.")
    }
}

/// Trial or licence status. Never modal.
struct LicenseBox: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.license.state {
        case .licensed:
            EmptyView()
        case .trial(let daysLeft):
            box(title: "Free trial · \(daysLeft) day\(daysLeft == 1 ? "" : "s") left",
                text: "Every tool is unlocked. Five stay free forever after.")
        case .trialEnded:
            box(title: "Trial ended",
                text: "The five free tools keep working. Unlock the rest once, no subscription.")
        }
    }

    private func box(title: String, text: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).fontWeight(.semibold)
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Buy FileCaddy · $19 once") { openURL(Links.buy) }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 2)
            }
        }
    }
}
