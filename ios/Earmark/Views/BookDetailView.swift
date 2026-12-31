import SwiftUI

struct BookDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: Player
    let book: AbsLibraryItem
    let progress: AbsMediaProgress?

    // The library list doesn't include chapters, so this screen fetches the full book.
    @State private var full: AbsLibraryItem?
    @State private var chaptersFailed = false

    private var chapters: [AbsChapter] { full?.media.chapters ?? [] }
    private var isCurrent: Bool { player.item?.id == book.id }

    var body: some View {
        GeometryReader { g in
            // Two halves on the unfolded Duo, unless the book turns out to have no chapters.
            if WideLayout.fitsHalvesBeside(g.size) && (full == nil || !chapters.isEmpty) {
                HStack(alignment: .top, spacing: WideLayout.gap) {
                    ScrollView { about.padding(.vertical).padding(.leading, 24) }
                        .frame(width: WideLayout.firstHalf(of: g.size.width, before: g.safeAreaInsets.leading, after: g.safeAreaInsets.trailing))
                    ScrollView { chapterSection.frame(maxWidth: .infinity).padding(.vertical).padding(.trailing, 16) }
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) { about; chapterSection }
                        .frame(maxWidth: WideLayout.fitsHalvesStacked(g.size) ? 560 : .infinity).padding().frame(maxWidth: .infinity)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadChapters() }
        .alert("Couldn't play this book", isPresented: Binding(get: { player.error != nil }, set: { if !$0 { player.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(player.error ?? "") }
    }

    /// Cover, titles, play button and description.
    private var about: some View {
        VStack(spacing: 16) {
            Cover(id: book.id).frame(maxWidth: 260).shadow(radius: 12, y: 6)
            VStack(spacing: 4) {
                Text(book.title).font(.title2.bold()).multilineTextAlignment(.center)
                if !book.author.isEmpty { Text(book.author).foregroundStyle(.secondary) }
                if let n = book.media.metadata.narratorName, !n.isEmpty {
                    Text("Narrated by \(n)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button {
                Haptics.press()
                if isCurrent { player.toggle() } else { Task { await player.open(book, api: session.api) } }
            } label: {
                Label(buttonTitle, systemImage: isCurrent && player.playing ? "pause.fill" : "play.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(player.loading)
            if let d = book.media.duration {
                Text(BookMath.format(d) + " total").font(.footnote).foregroundStyle(.secondary)
            }
            if let desc = book.media.metadata.description, !desc.isEmpty {
                Text(desc.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                    .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var chapterSection: some View {
        if chaptersFailed {
            Button("Couldn't load chapters. Try again") { Task { await loadChapters() } }.font(.footnote)
        } else if full == nil {
            ProgressView().padding(.top, 8)
        } else if !chapters.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(BookMath.chapterCount(chapters.count)).font(.title3.bold()).padding(.bottom, 6)
                ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Divider() }
                    ChapterRow(number: i + 1, chapter: c,
                               length: BookMath.chapterEnd(chapters, i, total: full?.media.duration ?? c.start) - c.start,
                               isCurrent: isCurrent && i == player.chapterIndex) { play(from: c) }
                        .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)
            .disabled(player.loading)
        }
    }

    private func play(from chapter: AbsChapter) {
        if isCurrent {
            player.seek(to: chapter.start)
            player.play()
        } else {
            Task { await player.open(book, api: session.api, at: chapter.start) }
        }
    }

    private func loadChapters() async {
        guard full == nil else { return }
        do {
            chaptersFailed = false
            full = try await session.api.item(book.id)
        } catch {
            // Leaving the screen cancels the request; that isn't a failure.
            chaptersFailed = !Task.isCancelled
        }
    }

    private var buttonTitle: String {
        if isCurrent { return player.playing ? "Pause" : "Resume" }
        if let p = progress, p.progress > 0, !p.isFinished { return "Resume" }
        return "Play"
    }
}
