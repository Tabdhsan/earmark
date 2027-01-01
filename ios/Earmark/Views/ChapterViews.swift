import SwiftUI

/// One chapter in a list: number, title, where it starts and how long it is.
struct ChapterRow: View {
    let number: Int
    let chapter: AbsChapter
    let length: Double
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.press()
            action()
        } label: {
            HStack(spacing: 12) {
                Group {
                    if isCurrent { Image(systemName: "speaker.wave.2.fill").accessibilityLabel("Current chapter") } else { Text("\(number)") }
                }
                .font(.footnote.monospacedDigit()).foregroundStyle(isCurrent ? Theme.accent : .secondary)
                .frame(minWidth: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(chapter.title).lineLimit(2).multilineTextAlignment(.leading)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? Theme.accent : .primary)
                    Text("Starts at \(BookMath.format(chapter.start))").font(.caption.monospacedDigit()).foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
                Text(BookMath.format(length)).font(.caption.monospacedDigit()).foregroundStyle(Color.secondary)
            }
            .contentShape(Rectangle())
        }
    }
}

/// The playing book's chapters. Starts at the current chapter; tap one to jump to it.
private struct PlayingChapters: View {
    @EnvironmentObject var player: Player
    /// For a list that stays on screen: tints the current row and scrolls along as chapters change.
    let staysOpen: Bool
    let onPick: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            List(Array(player.chapters.enumerated()), id: \.offset) { i, c in
                ChapterRow(number: i + 1, chapter: c,
                           length: BookMath.chapterEnd(player.chapters, i, total: player.duration) - c.start,
                           isCurrent: i == player.chapterIndex) {
                    player.seek(to: c.start)
                    onPick()
                }
                .id(i)
                .listRowBackground(rowBackground(i))
                // Inside the panel the system leaves no room after the chapter lengths.
                .listRowInsets(staysOpen ? EdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 20) : nil)
            }
            .listStyle(.plain)
            .onAppear { proxy.scrollTo(player.chapterIndex, anchor: .center) }
            .onChange(of: player.chapterIndex) { _, i in
                // No anchor: a row that's already visible, like one just tapped, stays put.
                if staysOpen { withAnimation { proxy.scrollTo(i) } }
            }
        }
    }

    /// nil keeps the system's background.
    private func rowBackground(_ i: Int) -> Color? {
        guard staysOpen else { return nil }
        return i == player.chapterIndex ? Theme.accent.opacity(0.12) : .clear
    }
}

/// The chapter list as a panel that stays next to (or under) the player on the unfolded Duo.
struct ChapterPanel: View {
    @EnvironmentObject var player: Player

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(BookMath.chapterCount(player.chapters.count)).font(.headline)
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            PlayingChapters(staysOpen: true, onPick: {}).scrollContentBackground(.hidden)
        }
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

/// The chapter view opened from the player when there's no room for the panel.
struct ChapterList: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PlayingChapters(staysOpen: false, onPick: { dismiss() })
                .navigationTitle("Chapters").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// The whole book as a thin bar with a mark at each chapter. Dragging moves from the current
/// position (a stray tap does nothing), ticking as it crosses into another chapter.
struct BookScrubber: View {
    @EnvironmentObject var player: Player
    /// Where the drag points right now, or nil when nobody is dragging.
    @Binding var scrub: Double?
    @State private var dragStart: Double?
    // Resets even when the system cancels the drag, which never calls onEnded.
    @GestureState private var dragging = false

    var body: some View {
        let total = max(player.duration, 1)
        let shown = scrub ?? player.position
        let ticks = BookMath.chapterTicks(player.chapters, total: total)
        GeometryReader { g in
            let width = g.size.width
            let height: CGFloat = scrub == nil ? 6 : 10
            ZStack(alignment: .leading) {
                Rectangle().fill(.secondary.opacity(0.25))
                Rectangle().fill(Theme.accent).frame(width: width * min(1, shown / total))
                ForEach(Array(ticks.enumerated()), id: \.offset) { _, f in
                    // Thinner marks for books with many chapters, so they don't swallow the bar.
                    Rectangle().fill(Color(.systemBackground)).frame(width: ticks.count > 60 ? 1 : 2).offset(x: width * f - 1)
                }
            }
            .frame(height: height).clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: scrub == nil)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .updating($dragging) { _, on, _ in on = true }
                    .onChanged { v in
                        // A mostly vertical swipe is someone closing the sheet, not scrubbing.
                        guard dragStart != nil || abs(v.translation.width) > abs(v.translation.height) else { return }
                        let start = dragStart ?? player.position
                        dragStart = start
                        let target = BookMath.scrub(from: start, dragged: v.translation.width, width: width, total: player.duration)
                        if chapter(at: target) != chapter(at: scrub ?? start) { Haptics.tick() }
                        scrub = target
                    }
                    .onEnded { _ in
                        if let scrub { player.seek(to: scrub); Haptics.tap() }
                        reset()
                    }
            )
        }
        .frame(height: 28)
        .onChange(of: dragging) { _, on in if !on { reset() } }
        .onDisappear { reset() }
        .accessibilityElement()
        .accessibilityLabel("Book position")
        .accessibilityValue("\(BookMath.format(shown)) of \(BookMath.format(player.duration))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.nextChapter()
            case .decrement: player.previousChapter()
            @unknown default: break
            }
        }
    }

    private func chapter(at position: Double) -> Int { BookMath.chapterIndex(player.chapters, position) }

    private func reset() { scrub = nil; dragStart = nil }
}
