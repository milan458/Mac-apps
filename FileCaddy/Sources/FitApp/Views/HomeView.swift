import FitCore
import FitTools
import SwiftUI

/// Home: a slideshow of favourite jobs beside the drop zone, this week's popular jobs, and a shelf of
/// fixes for phone files. On the right, the "make it fit" limits, the favourites and the newest files.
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
            GeometryReader { geo in
                let width = geo.size.width
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        RunningStrip()
                        HStack(spacing: 14) {
                            HeroCarousel()
                            DropZone(title: "Drop files or a folder", detail: "FileCaddy picks the right tool.", targeted: targeted) {
                                let urls = OpenPanel.chooseFiles()
                                if !urls.isEmpty { model.receive(urls) }
                            }
                            .dropDestination(for: URL.self) { urls, _ in
                                guard !urls.isEmpty else { return false }
                                model.receive(urls)
                                return true
                            } isTargeted: { targeted = $0 }
                            .frame(width: min(250, max(186, width * 0.25)))
                        }
                        .frame(height: HeroCarousel.height)
                        PopularShelf(width: width)
                        PhoneFixShelf()
                    }
                    .padding(.top, 6)
                    .padding(.bottom, WorkbenchLayout.bottom)
                    .frame(width: width, alignment: .leading)
                }
                .scrollIndicators(.never)
            }
            .padding(.bottom, -WorkbenchLayout.bottom)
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
        } accessory: {
            // Dropped when the window is too narrow for it beside the logo and the search field.
            ViewThatFits(in: .horizontal) {
                MonthSaved()
                Color.clear.frame(width: 0, height: 0)
            }
            .padding(.trailing, SearchField.width + 18)
        }
        .navigationTitle("Home")
    }
}

/// "413.1 MB saved this month" in the logo row. Opens Files.
private struct MonthSaved: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let saved = model.history.savedBytes(since: monthStart)
        Button { model.route = .files } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(ByteSize.format(saved)).font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                Text("saved this month").font(.system(size: 13)).foregroundStyle(.quiet)
            }
            .lineLimit(1)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("See what FileCaddy saved in Files")
    }
}

// MARK: - Hero

private struct HeroSlide: Identifiable {
    let toolID: String
    let badge: ToolBadge?
    let headline: String
    let pitch: String
    let action: String
    let file: String
    let change: String
    let done: String
    var ember = false
    var id: String { toolID }

    static let all = [
        HeroSlide(toolID: "compress-video", badge: .mostUsed, headline: "Shrink a video for Discord",
                  pitch: "Gets a 412 MB clip under 20 MB. It still looks the same.", action: "Drop a video",
                  file: "Beach day.mov", change: "412 MB → 18.6 MB", done: "Fits Discord", ember: true),
        HeroSlide(toolID: "remove-background", badge: .new, headline: "Cut out the background",
                  pitch: "On-device AI finds the subject. Nothing is uploaded.", action: "Drop a photo",
                  file: "Buddy.jpg", change: "Subject found", done: "Saved as PNG"),
        HeroSlide(toolID: "merge-pdfs", badge: nil, headline: "Make many PDFs into one",
                  pitch: "Put them in order, then save one tidy file.", action: "Drop PDFs",
                  file: "Q4 report.pdf", change: "3 files, 24 pages", done: "Merged"),
        HeroSlide(toolID: "transcribe", badge: .ai, headline: "Turn a voice memo into text",
                  pitch: "Get a transcript or subtitles in 50+ languages, offline.", action: "Drop audio",
                  file: "Voice memo 14.m4a", change: "12 min → 1,840 words", done: "Transcript ready"),
    ]
}

/// Four jobs, one at a time, each filling the whole box. Moves on by itself unless the pointer is on it.
private struct HeroCarousel: View {
    static let height: CGFloat = 276
    @State private var index = 0
    @State private var forward = true
    @State private var hovering = false

    var body: some View {
        let slides = HeroSlide.all
        GeometryReader { geo in
            ZStack {
                HeroSlideView(slide: slides[index], size: geo.size)
                    .id(index)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading),
                                            removal: .move(edge: forward ? .leading : .trailing)))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(alignment: .topTrailing) { controls(slides.count).padding(14) }
        }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        .onHover { hovering = $0 }
        .task(id: index) {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled && !hovering { go(index + 1, count: slides.count) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Featured tools")
    }

    private func go(_ next: Int, count: Int) {
        forward = next > index || (index == count - 1 && next == count)
        withAnimation(.smooth(duration: 0.45)) { index = (next + count) % count }
    }

    /// Dots, "1 of 4" and the arrows, in a small white pill.
    private func controls(_ count: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { k in
                    Button { go(k, count: count) } label: {
                        Capsule().fill(Color(hex: 0x14141E, alpha: k == index ? 0.75 : 0.25))
                            .frame(width: k == index ? 18 : 7, height: 7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show feature \(k + 1)")
                }
            }
            Text("\(index + 1) of \(count)").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(Color(hex: 0x1B2428))
                .fixedSize()
            HStack(spacing: 4) {
                ArrowButton(symbol: "chevron.left", label: "Previous", dark: true) { go(index - 1, count: count) }
                ArrowButton(symbol: "chevron.right", label: "Next", dark: true) { go(index + 1, count: count) }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(height: 36)
        .background(.white.opacity(0.92), in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }
}

private struct HeroSlideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appScheme) private var appScheme
    let slide: HeroSlide
    let size: CGSize
    @State private var targeted = false

    var body: some View {
        let wide = size.width >= 560
        let textWidth = wide ? size.width * 0.46 : size.width * 0.62
        ZStack(alignment: .topLeading) {
            background
            OffEdgeIllustration(toolID: slide.toolID, width: min(340, size.width * (wide ? 0.5 : 0.46)))
                .offset(x: 30, y: 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            if wide {
                ResultWindow(file: slide.file, change: slide.change, done: slide.done)
                    .offset(x: max(26 + textWidth + 22, size.width - 178 - 120), y: 64)
            }
            content.frame(width: textWidth, alignment: .leading).padding(26)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height)
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.95 : 0), lineWidth: 2.5))
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(slide.toolID, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
    }

    @ViewBuilder
    private var background: some View {
        if slide.ember {
            LinearGradient(stops: [.init(color: Color(hex: 0x2A0C07), location: 0), .init(color: Color(hex: 0x7A2412), location: 0.55),
                                   .init(color: Color(hex: 0xC8481F), location: 1)], startPoint: .top, endPoint: .bottom)
        } else {
            LinearGradient(colors: Tint.colors(KindStyle.category(forTool: slide.toolID), dark: appScheme == .dark), startPoint: .top, endPoint: .bottom)
        }
    }

    private var light: Bool { !slide.ember && appScheme == .light }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ToolArt(toolID: slide.toolID, size: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text(ToolNames.name(for: slide.toolID)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let badge = slide.badge { BadgePill(badge: badge) }
                }
            }
            Spacer(minLength: 12)
            Text(slide.headline).font(.system(size: 27, weight: .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(slide.pitch).font(.system(size: 14)).foregroundStyle(.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 7)
            Spacer(minLength: 14)
            Group {
                if light {
                    Button(slide.action) { model.open(slide.toolID) }.buttonStyle(DarkButtonStyle())
                } else {
                    Button(slide.action) { model.open(slide.toolID) }.buttonStyle(WhiteButtonStyle())
                }
            }
            .help("Open \(ToolNames.name(for: slide.toolID)). You can also drop files on this card.")
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(light ? Color(hex: 0x1B2428) : .white, light ? Color(hex: 0x4A5560) : .white.opacity(0.86))
        .environment(\.surface, light ? .card : .glass)
        .environment(\.colorScheme, light ? .light : .dark)
    }
}

// MARK: - Popular this week

private struct PopularShelf: View {
    @Environment(AppModel.self) private var model
    let width: CGFloat

    /// Number one gets the big card; two to seven are rows.
    private static let ranked: [(id: String, job: String)] = [
        ("heic-to-jpg", "Turn iPhone photos into JPGs"), ("compress-video", "Make a video fit Discord"),
        ("trim", "Cut a clip out of a long video"), ("extract-text", "Copy text out of a screenshot"),
        ("transcribe", "Turn a voice memo into text"), ("compress-pdf", "Make a PDF small enough to email"),
        ("merge-pdfs", "Combine PDFs into one file"),
    ]

    var body: some View {
        let rows = Array(Self.ranked.enumerated().dropFirst())
        let wide = width >= 860
        VStack(alignment: .leading, spacing: 12) {
            ShelfTitle(title: "Popular this week", detail: "What people run most") {
                SeeAllButton(title: "See all \(ToolCardItem.all.count)") {
                    model.toolFilter = nil
                    model.route = .tools
                }
            }
            if wide {
                HStack(alignment: .top, spacing: 16) {
                    FeaturedCard(id: Self.ranked[0].id, job: Self.ranked[0].job)
                        .frame(width: (width * 0.37).rounded(), height: 198)
                    columns(rows)
                }
            } else {
                FeaturedCard(id: Self.ranked[0].id, job: Self.ranked[0].job).frame(height: 176)
                columns(rows)
            }
        }
    }

    private func columns(_ rows: [(offset: Int, element: (id: String, job: String))]) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach([0, 1], id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(rows.filter { ($0.offset - 1) % 2 == column }, id: \.offset) { row in
                        PopularRow(rank: row.offset + 1, id: row.element.id, job: row.element.job)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct FeaturedCard: View {
    @Environment(AppModel.self) private var model
    let id: String
    let job: String
    @State private var targeted = false

    var body: some View {
        let category = KindStyle.category(forTool: id)
        GeometryReader { geo in
            let roomy = geo.size.width >= 380
            Button { model.open(id) } label: {
                ZStack(alignment: .topLeading) {
                    OffEdgeIllustration(toolID: id, width: min(250, geo.size.width * (roomy ? 0.5 : 0.42)), tilt: -4)
                        .offset(x: 30, y: roomy ? 40 : 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    if roomy {
                        ResultWindow(file: "IMG_2041.HEIC", change: "3.1 MB → JPG", done: "Done")
                            .offset(x: geo.size.width - 178 - 16, y: 16)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .center, spacing: 10) {
                            Text("1").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.quiet).opacity(0.7)
                            ToolArt(toolID: id, size: 50)
                        }
                        Spacer(minLength: 8)
                        Text(job).font(.system(size: 21, weight: .bold)).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                        Text("\(ToolNames.name(for: id)) · \(category.title)").font(.system(size: 12.5)).foregroundStyle(.quiet).padding(.top, 4)
                        Text("Opens anywhere: Windows, Android, any upload form.").font(.system(size: 12.5)).foregroundStyle(.quiet)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    }
                    .frame(width: roomy ? geo.size.width - 178 - 36 : geo.size.width * 0.58, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .padding(18)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tintCard(category, radius: 22)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.95 : 0), lineWidth: 2.5))
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("Number 1: \(job), \(ToolNames.name(for: id))")
    }
}

private struct PopularRow: View {
    @Environment(AppModel.self) private var model
    let rank: Int
    let id: String
    let job: String
    @State private var hovering = false
    @State private var targeted = false

    var body: some View {
        Button { model.open(id) } label: {
            HStack(spacing: 11) {
                Text("\(rank)").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(.quiet).frame(width: 14)
                ToolArt(toolID: id, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job).font(.system(size: 13.5, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { toolName; if let badge = ToolCatalog.badge(id), badge != .mostUsed { BadgePill(badge: badge, small: true) } }
                        toolName
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 66)
            .background(Color.white.opacity(targeted ? 0.22 : hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.leading, 8) }
        .onHover { hovering = $0 }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(id, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("Number \(rank): \(job), \(ToolNames.name(for: id))")
    }

    private var toolName: some View {
        Text(ToolNames.name(for: id)).font(.system(size: 12)).foregroundStyle(.quiet).lineLimit(1)
    }
}

// MARK: - Fix a phone file

private struct PhoneFix: Identifiable {
    let toolID: String
    let job: String
    let detail: String
    let symbol: String
    var badge: ToolBadge?
    var id: String { toolID }

    static let all = [
        PhoneFix(toolID: "heic-to-jpg", job: "Turn iPhone photos into JPGs", detail: "HEIC to JPG · JPG or PNG", symbol: "iphone"),
        PhoneFix(toolID: "screen-recording-to-mp4", job: "Fix a screen recording", detail: "Screen Recording to MP4 · MOV to MP4", symbol: "record.circle"),
        PhoneFix(toolID: "remove-metadata", job: "Strip location from photos", detail: "Remove Metadata · EXIF, GPS", symbol: "location.slash", badge: .privacy),
        PhoneFix(toolID: "fix-file-dates", job: "Fix wrong photo dates", detail: "Fix File Dates · uses each photo's date", symbol: "calendar", badge: .new),
        PhoneFix(toolID: "rotate-flip-video", job: "Turn a sideways video upright", detail: "Rotate & Flip Video · MP4, MOV", symbol: "rotate.right"),
        PhoneFix(toolID: "compress-video", job: "Send a long video on WhatsApp", detail: "Compress Video · fits 16 MB", symbol: "paperplane"),
        PhoneFix(toolID: "transcribe", job: "Turn a voice memo into text", detail: "Transcribe · 50+ languages", symbol: "waveform", badge: .ai),
        PhoneFix(toolID: "compress-images", job: "Make photos small enough to email", detail: "Compress Images · JPG, HEIC", symbol: "envelope"),
    ]
}

private struct PhoneFixShelf: View {
    @Environment(AppModel.self) private var model
    @State private var first = 0

    var body: some View {
        let items = PhoneFix.all
        VStack(alignment: .leading, spacing: 12) {
            ShelfTitle(title: "Fix a phone file", detail: "Things your iPhone hands you") {
                HStack(spacing: 10) {
                    SeeAllButton(title: "See all") {
                        model.toolFilter = nil
                        model.route = .tools
                    }
                    ArrowButton(symbol: "chevron.left", label: "Scroll back") { first = max(0, first - 2) }
                        .disabled(first == 0)
                    ArrowButton(symbol: "chevron.right", label: "Scroll on") { first = min(items.count - 1, first + 2) }
                        .disabled(first >= items.count - 2)
                }
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 14) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                            PhoneFixCard(item: item).id(offset)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.never)
                .onChange(of: first) { _, value in
                    withAnimation(.smooth) { proxy.scrollTo(value, anchor: .leading) }
                }
            }
            .padding(.vertical, -4)
        }
    }
}

private struct PhoneFixCard: View {
    @Environment(AppModel.self) private var model
    let item: PhoneFix
    @State private var targeted = false

    var body: some View {
        Button { model.open(item.toolID) } label: {
            ZStack(alignment: .topLeading) {
                Image(systemName: item.symbol)
                    .font(.system(size: 92, weight: .light))
                    .opacity(0.12)
                    .rotationEffect(.degrees(-10))
                    .offset(x: 22, y: 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    ToolArt(toolID: item.toolID, size: 46)
                    Spacer(minLength: 6)
                    Text(item.job).font(.system(size: 15, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(item.detail).font(.system(size: 11.5)).foregroundStyle(.quiet).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(width: 214, height: 154)
            .overlay(alignment: .topTrailing) {
                if let badge = item.badge { BadgePill(badge: badge, small: true).padding(12) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tintCard(KindStyle.category(forTool: item.toolID), radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(targeted ? 0.95 : 0), lineWidth: 2.5))
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            model.open(item.toolID, files: FileIntake.expand(urls))
            return true
        } isTargeted: { targeted = $0 }
        .accessibilityLabel("\(item.job). \(item.detail)")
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

    private var title: String {
        guard let days = model.license.trialDaysLeft else { return "Free trial ended" }
        return days == 1 ? "Free trial: last day" : "Free trial: \(days) days left"
    }

    private var detail: String {
        model.license.trialDaysLeft == nil
            ? "Keep every tool for $19 once, no subscription, 7-day refund. Already bought it? Enter your key."
            : "Every tool works until then. Keep them for $19 once, no subscription. Already bought it? Enter your key."
    }

    var body: some View {
        if !model.license.isLicensed {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).fontWeight(.semibold)
                Text(detail)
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
