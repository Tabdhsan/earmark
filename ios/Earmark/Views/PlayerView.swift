import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var player: Player
    /// Set when the player covers the screen instead of being a sheet: it then closes itself.
    var onClose: (() -> Void)?
    /// A drag on the chapter slider. It keeps its chapter, even if playback runs into the next one meanwhile.
    @State private var chapterScrub: (index: Int, position: Double)?
    @State private var bookScrub: Double?
    @State private var showChapters = false
    @State private var showSettings = false

    private let handleTop: CGFloat = 8, handleHeight: CGFloat = 5, handleGap: CGFloat = 18

    private let rates: [Float] = [0.75, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    var body: some View {
        if let book = player.item {
            GeometryReader { g in
                let arrangement = WideLayout.player(in: g.size, hasChapters: !player.chapters.isEmpty)
                VStack(spacing: handleGap) {
                    Capsule().fill(.secondary.opacity(0.4)).frame(width: 40, height: handleHeight).padding(.top, handleTop)
                    switch arrangement {
                    case .stacked:
                        column(book, spacing: 18, chapterButton: true).padding(.horizontal, 24)
                    case .coverBeside:
                        coverBeside(book, in: g.size, spacing: 18, chapterButton: true)
                    case .chaptersBeside:
                        HStack(spacing: WideLayout.gap) {
                            column(book, spacing: 14, chapterButton: false).padding(.leading, 24)
                                .frame(width: g.leftHalf)
                            ChapterPanel().padding(.trailing, 16)
                        }
                        .padding(.bottom, 16)
                    case .chaptersBelow:
                        // The top half also holds the drag handle.
                        let top = max(0, g.topHalf - handleTop - handleHeight - handleGap)
                        VStack(spacing: WideLayout.gap) {
                            // Tighter than elsewhere, so the controls fit in half the height.
                            coverBeside(book, in: CGSize(width: g.size.width, height: top), spacing: 10, chapterButton: false)
                                .frame(height: top)
                            ChapterPanel().padding(.horizontal, 16)
                        }
                        .padding(.bottom, 16)
                    }
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) { if let onClose { closeStrip(onClose) } }
                .onChange(of: arrangement) { _, new in
                    // Turning the phone swaps the controls: drop a half-done drag, and close the chapter
                    // sheet if the list is on screen now.
                    chapterScrub = nil
                    if new.showsChapters { showChapters = false }
                }
            }
            .sheet(isPresented: $showChapters) { ChapterList() }
            .sheet(isPresented: $showSettings) { SkipSettings().presentationDetents([.medium]) }
            .alert("Playback problem", isPresented: Binding(get: { player.error != nil }, set: { if !$0 { player.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(player.error ?? "") }
        } else {
            ContentUnavailableView("Nothing playing", systemImage: "headphones")
        }
    }

    /// Closes the player with a button or a swipe down on the top strip, which a sheet does by itself.
    private func closeStrip(_ onClose: @escaping () -> Void) -> some View {
        Color.clear.frame(height: 44).contentShape(Rectangle())
            .gesture(DragGesture().onEnded { if $0.translation.height > 60 { onClose() } })
            .overlay(alignment: .leading) {
                Button(action: onClose) {
                    Image(systemName: "chevron.down").font(.headline).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Close player")
                .padding(.leading, 12)
            }
    }

    /// Everything in one column.
    private func column(_ book: AbsLibraryItem, spacing: CGFloat, chapterButton: Bool) -> some View {
        VStack(spacing: spacing) {
            Cover(id: book.id).frame(maxWidth: 300).shadow(radius: 16, y: 8).padding(.top, 8)
            titles(book, chapterButton: chapterButton)
            controls(chapterButton: chapterButton)
            // Lowest priority, so the cover gets the free height before the spacer does.
            Spacer(minLength: 0).layoutPriority(-1)
        }
    }

    /// Cover on the left, controls on the right.
    private func coverBeside(_ book: AbsLibraryItem, in size: CGSize, spacing: CGFloat, chapterButton: Bool) -> some View {
        let stack = VStack(spacing: spacing) {
            titles(book, chapterButton: chapterButton)
            controls(chapterButton: chapterButton)
        }
        return HStack(alignment: .center, spacing: 32) {
            Cover(id: book.id).frame(maxWidth: min(size.height * 0.7, size.width * 0.36))
                .shadow(radius: 16, y: 8)
            // Scrolls only when the controls don't fit (a phone in landscape).
            ViewThatFits(in: .vertical) {
                stack
                ScrollView { stack }
            }
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity)
    }

    /// `chapterButton` is off when the chapter list is already on screen.
    private func titles(_ book: AbsLibraryItem, chapterButton: Bool) -> some View {
        VStack(spacing: 4) {
            if let chapter = shownChapter, chapterButton {
                Button { openChapters() } label: {
                    HStack(spacing: 6) {
                        Text(chapter.title).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(Theme.accent)
                    }
                    .font(.headline)
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Shows all chapters")
            } else {
                Text(shownChapter?.title ?? book.title).font(.headline).lineLimit(1)
            }
            Text(book.title + (book.author.isEmpty ? "" : " · \(book.author)"))
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private func controls(chapterButton: Bool) -> some View {
        scrubbers
        transport
        VolumeRow().padding(.horizontal, 4)
        bottomBar(chapterButton: chapterButton)
    }

    // MARK: Scrubbing

    /// The position on screen: where a drag points, else where playback is.
    private var shown: Double { bookScrub ?? chapterScrub?.position ?? player.position }

    private var shownIndex: Int {
        if let bookScrub { return BookMath.chapterIndex(player.chapters, bookScrub) }
        return chapterScrub?.index ?? player.chapterIndex
    }

    private var shownChapter: AbsChapter? {
        player.chapters.indices.contains(shownIndex) ? player.chapters[shownIndex] : nil
    }

    // The slider covers the current chapter when there are chapters, else the whole book.
    private var range: ClosedRange<Double> {
        if let c = shownChapter {
            let end = BookMath.chapterEnd(player.chapters, shownIndex, total: player.duration)
            if end > c.start { return c.start...end }
        }
        return 0...max(player.duration, 1)
    }

    private var scrubbers: some View {
        let range = range
        let position = min(max(shown, range.lowerBound), range.upperBound)
        let left = "\(BookMath.format(max(0, player.duration - shown) / Double(player.rate))) left in book"
        return VStack(spacing: 4) {
            Slider(value: Binding(get: { position },
                                  set: { chapterScrub = (chapterScrub?.index ?? player.chapterIndex, $0) }),
                   in: range,
                   onEditingChanged: { editing in
                       if !editing, let s = chapterScrub { player.seek(to: s.position); Haptics.tap(); chapterScrub = nil }
                   })
                .accessibilityLabel(shownChapter == nil ? "Book position" : "Chapter position")
                .accessibilityValue("\(BookMath.format(position - range.lowerBound)) of \(BookMath.format(range.upperBound - range.lowerBound))")
            HStack {
                Text(BookMath.format(position - range.lowerBound))
                Spacer()
                Text(shownChapter == nil ? left : "Chapter \(shownIndex + 1) of \(player.chapters.count)")
                Spacer()
                Text("-" + BookMath.format(range.upperBound - position))
            }
            if player.chapters.count > 1 {
                BookScrubber(scrub: $bookScrub).padding(.top, 6)
                HStack {
                    Text(BookMath.format(shown))
                    Spacer()
                    Text(left)
                }
            }
        }
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }

    private func openChapters() {
        Haptics.tap()
        showChapters = true
    }

    private var transport: some View {
        HStack {
            Button { Haptics.tap(); player.previousChapter() } label: { Image(systemName: "backward.end.fill").font(.title2) }
                .accessibilityLabel("Previous chapter")
            Spacer()
            Button { Haptics.tap(); player.skip(-player.skipBack) } label: { skipIcon("gobackward", player.skipBack) }
            Spacer()
            Button { Haptics.press(); player.toggle() } label: {
                Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 72))
            }
            Spacer()
            Button { Haptics.tap(); player.skip(player.skipForward) } label: { skipIcon("goforward", player.skipForward) }
            Spacer()
            Button { Haptics.tap(); player.nextChapter() } label: { Image(systemName: "forward.end.fill").font(.title2) }
                .accessibilityLabel("Next chapter")
                .disabled(player.chapterIndex + 1 >= player.chapters.count)
        }
        .foregroundStyle(.primary)
        .overlay { if player.loading { ProgressView() } }
    }

    private func skipIcon(_ base: String, _ seconds: Double) -> some View {
        let n = Int(seconds)
        let name = [10, 15, 30, 45, 60].contains(n) ? "\(base).\(n)" : base
        return Image(systemName: name).font(.title)
    }

    private func bottomBar(chapterButton: Bool) -> some View {
        HStack {
            Menu {
                ForEach(rates, id: \.self) { r in
                    Button { Haptics.tick(); player.setRate(r) } label: {
                        if r == player.rate { Label(rateLabel(r), systemImage: "checkmark") } else { Text(rateLabel(r)) }
                    }
                }
            } label: { pill(rateLabel(player.rate), "speedometer") }
            Spacer(minLength: 4)
            Menu {
                Button("Off") { Haptics.tick(); player.setSleep(.off) }
                Button("End of chapter") { Haptics.tick(); player.setSleep(.endOfChapter) }
                ForEach([5, 10, 15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) minutes") { Haptics.tick(); player.setSleep(.timer(endsAt: Date().addingTimeInterval(Double(m) * 60))) }
                }
            } label: { pill(sleepLabel, "moon.zzz") }
            Spacer(minLength: 4)
            if chapterButton {
                Button { openChapters() } label: { pill("Chapters", "list.bullet") }.disabled(player.chapters.isEmpty)
                Spacer(minLength: 4)
            }
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
        }
        .font(.subheadline)
    }

    private var sleepLabel: String {
        switch player.sleep {
        case .off: return "Sleep"
        case .endOfChapter: return "Chapter end"
        case .timer(let end):
            return BookMath.format(max(0, end.timeIntervalSinceNow))
        }
    }

    private func rateLabel(_ r: Float) -> String {
        String(format: r == r.rounded() ? "%.0f×" : (r * 10 == (r * 10).rounded() ? "%.1f×" : "%.2f×"), r)
    }

    private func pill(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 10).padding(.vertical, 6)
            .background(.secondary.opacity(0.12), in: Capsule())
    }
}

struct SkipSettings: View {
    @EnvironmentObject var player: Player
    private let options: [Double] = [10, 15, 30, 45, 60]
    var body: some View {
        NavigationStack {
            Form {
                Picker("Skip back", selection: $player.skipBack) {
                    ForEach(options, id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                Picker("Skip forward", selection: $player.skipForward) {
                    ForEach(options, id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
            }
            .navigationTitle("Playback").navigationBarTitleDisplayMode(.inline)
        }
    }
}
