import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var session: Session
    @State private var libraries: [AbsLibrary] = []
    @State private var selected: String?
    @State private var items: [AbsLibraryItem] = []
    @State private var progress: [String: AbsMediaProgress] = [:]
    @State private var query = ""
    @State private var loading = true
    @State private var error: String?
    @State private var showFeedback = false

    private var filtered: [AbsLibraryItem] {
        guard !query.isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.author.localizedCaseInsensitiveContains(query) }
    }

    private var inProgress: [AbsLibraryItem] {
        items.filter { if let p = progress[$0.id] { return !p.isFinished && p.progress > 0 } else { return false } }
    }

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if let error {
                    ContentUnavailableView("Couldn't load your library", systemImage: "wifi.exclamationmark", description: Text(error))
                } else if loading && items.isEmpty {
                    ProgressView().padding(.top, 80)
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        if query.isEmpty && !inProgress.isEmpty {
                            Text("Continue listening").font(.title3.bold())
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(inProgress) { book in
                                        NavigationLink(value: book) { BookTile(book: book, progress: progress[book.id]).frame(width: 140) }
                                    }
                                }
                            }
                        }
                        Text(query.isEmpty ? "All books" : "Results").font(.title3.bold())
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(filtered) { book in
                                NavigationLink(value: book) { BookTile(book: book, progress: progress[book.id]) }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle(libraries.first { $0.id == selected }?.name ?? "Library")
            .searchable(text: $query, prompt: "Title or author")
            .navigationDestination(for: AbsLibraryItem.self) { BookDetailView(book: $0, progress: progress[$0.id]) }
            .refreshable { await load() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showFeedback = true } label: { Image(systemName: "bubble.left.and.text.bubble.right") }
                        .accessibilityLabel("Feedback")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if libraries.count > 1 {
                            Picker("Library", selection: $selected) {
                                ForEach(libraries) { Text($0.name).tag(Optional($0.id)) }
                            }
                        }
                        Button("Sign out", role: .destructive) { session.signOut() }
                    } label: { Image(systemName: "person.crop.circle") }
                }
            }
            .sheet(isPresented: $showFeedback) {
                FeedbackSheet(context: "\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) pt")
            }
            .task { await load() }
            .onChange(of: selected) { _, _ in Task { await loadItems() } }
        }
    }

    private func load() async {
        do {
            error = nil
            libraries = try await session.api.libraries().filter { $0.mediaType == "book" }
            if selected == nil { selected = libraries.first?.id }
            await loadItems()
        } catch { self.error = error.localizedDescription; loading = false }
    }

    private func loadItems() async {
        guard let selected else { loading = false; return }
        loading = true
        defer { loading = false }
        do {
            items = try await session.api.items(library: selected)
            let me = try await session.api.me()
            progress = Dictionary((me.mediaProgress ?? []).map { ($0.libraryItemId, $0) }, uniquingKeysWith: { a, _ in a })
        } catch { self.error = error.localizedDescription }
    }
}

struct Cover: View {
    @EnvironmentObject var session: Session
    let id: String
    var body: some View {
        AsyncImage(url: session.api.coverURL(id)) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            ZStack { Color.secondary.opacity(0.15); Image(systemName: "book.closed").foregroundStyle(.secondary) }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct BookTile: View {
    let book: AbsLibraryItem
    let progress: AbsMediaProgress?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Cover(id: book.id)
                .overlay(alignment: .bottom) {
                    if let p = progress, p.progress > 0 {
                        GeometryReader { g in
                            Rectangle().fill(p.isFinished ? Color.green : Theme.accent)
                                .frame(width: g.size.width * min(1, p.progress), height: 4)
                        }
                        .frame(height: 4)
                    }
                }
            Text(book.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
            Text(book.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .multilineTextAlignment(.leading)
    }
}
