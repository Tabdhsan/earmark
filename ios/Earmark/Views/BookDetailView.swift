import SwiftUI

struct BookDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: Player
    let book: AbsLibraryItem
    let progress: AbsMediaProgress?

    private var isCurrent: Bool { player.item?.id == book.id }

    var body: some View {
        ScrollView {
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
                    if isCurrent { player.toggle() } else { Task { await player.open(book, api: session.api) } }
                } label: {
                    Label(buttonTitle, systemImage: isCurrent && player.playing ? "pause.fill" : "play.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                if let d = book.media.duration {
                    Text(BookMath.format(d) + " total").font(.footnote).foregroundStyle(.secondary)
                }
                if let desc = book.media.metadata.description, !desc.isEmpty {
                    Text(desc.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                        .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var buttonTitle: String {
        if isCurrent { return player.playing ? "Pause" : "Resume" }
        if let p = progress, p.progress > 0, !p.isFinished { return "Resume" }
        return "Play"
    }
}
