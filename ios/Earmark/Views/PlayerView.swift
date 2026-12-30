import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var scrubbing: Double?
    @State private var showChapters = false
    @State private var showSettings = false

    private let rates: [Float] = [0.75, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    var body: some View {
        if let book = player.item {
            GeometryReader { g in
                let wide = g.size.width > 600 && g.size.width > g.size.height
                VStack(spacing: 18) {
                    Capsule().fill(.secondary.opacity(0.4)).frame(width: 40, height: 5).padding(.top, 8)
                    if wide {
                        // Unfolded / landscape: cover on the left, controls on the right.
                        HStack(alignment: .center, spacing: 32) {
                            Cover(id: book.id).frame(maxWidth: min(g.size.height * 0.7, g.size.width * 0.4))
                                .shadow(radius: 16, y: 8)
                            VStack(spacing: 18) { titles(book); controls }.frame(maxWidth: 520)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        Cover(id: book.id).frame(maxWidth: 300).shadow(radius: 16, y: 8).padding(.top, 8)
                        titles(book)
                        controls
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .sheet(isPresented: $showChapters) { ChapterList() }
            .sheet(isPresented: $showSettings) { SkipSettings().presentationDetents([.medium]) }
            .alert("Playback problem", isPresented: Binding(get: { player.error != nil }, set: { if !$0 { player.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(player.error ?? "") }
        } else {
            ContentUnavailableView("Nothing playing", systemImage: "headphones")
        }
    }

    private func titles(_ book: AbsLibraryItem) -> some View {
        VStack(spacing: 4) {
            Text(player.currentChapter?.title ?? book.title).font(.headline).lineLimit(1)
            Text(book.title + (book.author.isEmpty ? "" : " · \(book.author)"))
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder private var controls: some View {
        scrubber
        transport
        VolumeRow().padding(.horizontal, 4)
        bottomBar
    }

    // Scrubs within the current chapter when there are chapters, else the whole book.
    private var range: ClosedRange<Double> {
        if let c = player.currentChapter, c.end > c.start { return c.start...c.end }
        return 0...max(player.duration, 1)
    }

    private var scrubber: some View {
        let shown = scrubbing ?? player.position
        return VStack(spacing: 4) {
            Slider(value: Binding(get: { min(max(shown, range.lowerBound), range.upperBound) },
                                  set: { scrubbing = $0 }),
                   in: range,
                   onEditingChanged: { editing in
                       if !editing, let s = scrubbing { player.seek(to: s); scrubbing = nil }
                   })
            HStack {
                Text(BookMath.format(shown - range.lowerBound))
                Spacer()
                Text("\(BookMath.format(max(0, player.duration - shown) / Double(player.rate))) left in book")
                Spacer()
                Text("-" + BookMath.format(range.upperBound - shown))
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack {
            Button { player.previousChapter() } label: { Image(systemName: "backward.end.fill").font(.title2) }
            Spacer()
            Button { player.skip(-player.skipBack) } label: { skipIcon("gobackward", player.skipBack) }
            Spacer()
            Button { player.toggle() } label: {
                Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 72))
            }
            Spacer()
            Button { player.skip(player.skipForward) } label: { skipIcon("goforward", player.skipForward) }
            Spacer()
            Button { player.nextChapter() } label: { Image(systemName: "forward.end.fill").font(.title2) }
        }
        .foregroundStyle(.primary)
        .overlay { if player.loading { ProgressView() } }
    }

    private func skipIcon(_ base: String, _ seconds: Double) -> some View {
        let n = Int(seconds)
        let name = [10, 15, 30, 45, 60].contains(n) ? "\(base).\(n)" : base
        return Image(systemName: name).font(.title)
    }

    private var bottomBar: some View {
        HStack {
            Menu {
                ForEach(rates, id: \.self) { r in
                    Button { player.setRate(r) } label: {
                        if r == player.rate { Label(rateLabel(r), systemImage: "checkmark") } else { Text(rateLabel(r)) }
                    }
                }
            } label: { pill(rateLabel(player.rate), "speedometer") }
            Spacer()
            Menu {
                Button("Off") { player.setSleep(.off) }
                Button("End of chapter") { player.setSleep(.endOfChapter) }
                ForEach([5, 10, 15, 30, 45, 60], id: \.self) { m in
                    Button("\(m) minutes") { player.setSleep(.timer(endsAt: Date().addingTimeInterval(Double(m) * 60))) }
                }
            } label: { pill(sleepLabel, "moon.zzz") }
            Spacer()
            Button { showChapters = true } label: { pill("Chapters", "list.bullet") }.disabled(player.chapters.isEmpty)
            Spacer()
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
        Label(text, systemImage: icon).padding(.horizontal, 10).padding(.vertical, 6)
            .background(.secondary.opacity(0.12), in: Capsule())
    }
}

struct ChapterList: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(Array(player.chapters.enumerated()), id: \.offset) { i, c in
                    Button {
                        player.seek(to: c.start)
                        dismiss()
                    } label: {
                        HStack {
                            Text(c.title).foregroundStyle(i == player.chapterIndex ? Theme.accent : .primary)
                            Spacer()
                            Text(BookMath.format(c.end - c.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .id(i)
                }
                .onAppear { proxy.scrollTo(player.chapterIndex, anchor: .center) }
            }
            .navigationTitle("Chapters").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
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
