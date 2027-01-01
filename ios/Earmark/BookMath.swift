import Foundation

// Pure player math: a book is N audio files played back to back. We keep one
// GLOBAL position and map it to (track, local time) and back.
// Port of the web app's src/lib/audio.ts; unit-tested in EarmarkTests.

struct Track: Hashable {
    let index: Int
    let ino: String
    let startOffset: Double
    let duration: Double
    let title: String
}

struct Located: Equatable {
    let trackIndex: Int
    let localTime: Double
}

enum BookMath {
    static func buildTracks(_ files: [AbsAudioFile]) -> [Track] {
        var offset = 0.0
        return files.sorted { $0.index < $1.index }.map { f in
            let t = Track(index: f.index, ino: f.ino, startOffset: offset, duration: f.duration,
                          title: f.metadata?.filename ?? "Track \(f.index)")
            offset += f.duration
            return t
        }
    }

    static func totalDuration(_ tracks: [Track]) -> Double {
        tracks.reduce(0) { $0 + $1.duration }
    }

    /// Track containing `global`, clamped to the book. The exact end resolves to the last track.
    static func locate(_ tracks: [Track], _ global: Double) -> Located {
        guard !tracks.isEmpty else { return Located(trackIndex: 0, localTime: 0) }
        let g = max(0, min(global, totalDuration(tracks)))
        for (i, t) in tracks.enumerated() {
            if g < t.startOffset + t.duration || i == tracks.count - 1 {
                return Located(trackIndex: i, localTime: max(0, g - t.startOffset))
            }
        }
        return Located(trackIndex: tracks.count - 1, localTime: tracks[tracks.count - 1].duration)
    }

    static func toGlobal(_ tracks: [Track], _ trackIndex: Int, _ local: Double) -> Double {
        guard tracks.indices.contains(trackIndex) else { return 0 }
        return tracks[trackIndex].startOffset + local
    }

    /// Index of the chapter containing `global`, or -1.
    static func chapterIndex(_ chapters: [AbsChapter], _ global: Double) -> Int {
        guard !chapters.isEmpty else { return -1 }
        for (i, c) in chapters.enumerated() {
            let end = c.end > 0 ? c.end : (i + 1 < chapters.count ? chapters[i + 1].start : .infinity)
            if global >= c.start && global < end { return i }
        }
        return global >= chapters[chapters.count - 1].start ? chapters.count - 1 : -1
    }

    /// Where chapter `i` ends. A missing end (0) falls back to the next chapter's start, or the book's end.
    static func chapterEnd(_ chapters: [AbsChapter], _ i: Int, total: Double) -> Double {
        if chapters[i].end > 0 { return chapters[i].end }
        return i + 1 < chapters.count ? chapters[i + 1].start : total
    }

    /// Chapter starts as fractions 0..1 of the book, without marks at the very start or end.
    static func chapterTicks(_ chapters: [AbsChapter], total: Double) -> [Double] {
        guard total > 0 else { return [] }
        return chapters.map { $0.start / total }.filter { $0 > 0 && $0 < 1 }
    }

    /// Position after dragging a whole-book bar of `width` points by `dragged` points, kept inside the book.
    static func scrub(from start: Double, dragged: Double, width: Double, total: Double) -> Double {
        guard width > 0 else { return start }
        return min(max(0, start + dragged / width * total), total)
    }

    static func chapterCount(_ n: Int) -> String { n == 1 ? "1 chapter" : "\(n) chapters" }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = Int(max(0, seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
