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

    private var isUnfolded: Bool { WideLayout.isUnfolded(window: window) }

    /// Unfolding takes the sheet away but leaves the player open, so that doesn't count as closing it.
    private var playerSheet: Binding<Bool> {
        Binding(get: { showPlayer && !isUnfolded }, set: { if !$0 && !isUnfolded { showPlayer = false } })
    }

    private func openPlayer() {
        // A sheet puts the library's search keyboard away by itself; covering the screen doesn't.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.snappy) { showPlayer = true }
    }

    private func closePlayer() { withAnimation(.snappy) { showPlayer = false } }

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
                            MiniPlayer { openPlayer() }
                        }
                    }
                    .accessibilityHidden(showPlayer && isUnfolded)
                    .sheet(isPresented: playerSheet) { PlayerView() }
                    .overlay {
                        // iOS caps the width of sheets, which leaves no room for the chapters next to
                        // the player. So on the unfolded Duo it covers the screen instead.
                        if showPlayer && isUnfolded {
                            PlayerView(onClose: closePlayer)
                                .background(Color(.systemBackground).ignoresSafeArea())
                                .accessibilityElement(children: .contain)
                                .accessibilityAddTraits(.isModal)
                                .accessibilityAction(.escape) { closePlayer() }
                                .transition(.move(edge: .bottom))
                        }
                    }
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
