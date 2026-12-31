import SwiftUI

@main
struct EarmarkApp: App {
    @StateObject private var session = Session()
    @StateObject private var player = Player()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(player)
                .tint(Theme.accent)
                .task { await session.restore() }
                .onChange(of: phase) { _, p in
                    if p == .background { Task { await player.saveNow() } }
                }
        }
    }
}

enum Theme {
    static let accent = Color(red: 0.93, green: 0.45, blue: 0.27)
}

struct RootView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: Player
    @State private var showPlayer = false
    @State private var window = CGSize.zero

    var body: some View {
        Group {
            if session.restoring {
                ProgressView()
            } else if session.user == nil {
                LoginView()
            } else {
                LibraryView()
                    .safeAreaInset(edge: .bottom) {
                        if player.item != nil {
                            MiniPlayer { showPlayer = true }
                        }
                    }
                    // Captured, so the open player also gets the new size when the Duo folds.
                    .sheet(isPresented: $showPlayer) { [window] in PlayerView().playerSheetSizing(window: window) }
            }
        }
        .background {
            // The whole window, safe areas included. It changes when the Duo folds or turns.
            GeometryReader { g in
                Color.clear.onChange(of: g.size, initial: true) { _, size in window = size }
            }
            .ignoresSafeArea()
        }
    }
}
