import SwiftUI

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    let onOpen: () -> Void

    var body: some View {
        if let book = player.item {
            HStack(spacing: 12) {
                Cover(id: book.id).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(player.currentChapter?.title ?? book.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { Haptics.tap(); player.skip(-player.skipBack) } label: { Image(systemName: "gobackward").font(.title3) }
                Button { Haptics.press(); player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 36)
                }
            }
            .foregroundStyle(.primary)
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .bottom) {
                GeometryReader { g in
                    Capsule().fill(Theme.accent)
                        .frame(width: g.size.width * (player.duration > 0 ? player.position / player.duration : 0), height: 3)
                }
                .frame(height: 3).padding(.horizontal, 12)
            }
            .padding(.horizontal, 12).padding(.bottom, 4)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
        }
    }
}
