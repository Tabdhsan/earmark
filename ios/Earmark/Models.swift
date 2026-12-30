import Foundation

// Audiobookshelf API shapes: only the fields Earmark uses (mirrors src/lib/types.ts).

struct AbsUser: Codable {
    let id: String
    let username: String
    let token: String?
    let mediaProgress: [AbsMediaProgress]?
}

struct AbsLibrary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let mediaType: String
}

struct AbsChapter: Codable, Hashable {
    let id: Int
    let start: Double
    let end: Double
    let title: String
}

struct AbsAudioFile: Codable, Hashable {
    struct Meta: Codable, Hashable { let filename: String? }
    let index: Int
    let ino: String
    let duration: Double
    let metadata: Meta?
}

struct AbsMetadata: Codable, Hashable {
    let title: String?
    let authorName: String?
    let narratorName: String?
    let seriesName: String?
    let description: String?
}

struct AbsMedia: Codable, Hashable {
    let coverPath: String?
    let duration: Double?
    let metadata: AbsMetadata
    let chapters: [AbsChapter]?
    let audioFiles: [AbsAudioFile]?
}

struct AbsLibraryItem: Codable, Identifiable, Hashable {
    let id: String
    let media: AbsMedia

    var title: String { media.metadata.title ?? "Untitled" }
    var author: String { media.metadata.authorName ?? "" }
}

struct AbsMediaProgress: Codable, Hashable {
    let libraryItemId: String
    let currentTime: Double
    let duration: Double
    let progress: Double
    let isFinished: Bool
}
