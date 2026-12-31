import XCTest
@testable import Earmark

final class BookMathTests: XCTestCase {
    private func file(_ i: Int, _ d: Double) -> AbsAudioFile { AbsAudioFile(index: i, ino: "ino\(i)", duration: d, metadata: nil) }

    // Files arrive out of order; tracks must follow ABS index order with running offsets.
    private lazy var tracks = BookMath.buildTracks([file(2, 300), file(1, 100), file(3, 50)])

    func testBuildTracksOrdersAndOffsets() {
        XCTAssertEqual(tracks.map(\.index), [1, 2, 3])
        XCTAssertEqual(tracks.map(\.startOffset), [0, 100, 400])
        XCTAssertEqual(BookMath.totalDuration(tracks), 450)
    }

    func testLocateAcrossFiles() {
        XCTAssertEqual(BookMath.locate(tracks, 0), Located(trackIndex: 0, localTime: 0))
        XCTAssertEqual(BookMath.locate(tracks, 99.5), Located(trackIndex: 0, localTime: 99.5))
        XCTAssertEqual(BookMath.locate(tracks, 100), Located(trackIndex: 1, localTime: 0))
        XCTAssertEqual(BookMath.locate(tracks, 420), Located(trackIndex: 2, localTime: 20))
    }

    func testLocateClampsAndEndResolvesToLastTrack() {
        XCTAssertEqual(BookMath.locate(tracks, -5), Located(trackIndex: 0, localTime: 0))
        XCTAssertEqual(BookMath.locate(tracks, 450), Located(trackIndex: 2, localTime: 50))
        XCTAssertEqual(BookMath.locate(tracks, 9999), Located(trackIndex: 2, localTime: 50))
        XCTAssertEqual(BookMath.locate([], 10), Located(trackIndex: 0, localTime: 0))
    }

    func testToGlobalRoundTrip() {
        XCTAssertEqual(BookMath.toGlobal(tracks, 1, 25), 125)
        XCTAssertEqual(BookMath.toGlobal(tracks, 9, 25), 0)
    }

    func testChapterIndex() {
        let ch = [AbsChapter(id: 0, start: 0, end: 60, title: "One"),
                  AbsChapter(id: 1, start: 60, end: 200, title: "Two"),
                  AbsChapter(id: 2, start: 200, end: 0, title: "Three")] // end 0 = open-ended
        XCTAssertEqual(BookMath.chapterIndex(ch, 0), 0)
        XCTAssertEqual(BookMath.chapterIndex(ch, 59.9), 0)
        XCTAssertEqual(BookMath.chapterIndex(ch, 60), 1)
        XCTAssertEqual(BookMath.chapterIndex(ch, 5000), 2)
        XCTAssertEqual(BookMath.chapterIndex([], 10), -1)
    }

    // Some servers leave `end` at 0: fall back to the next chapter's start, or the book's end.
    func testChapterEndFillsInMissingEnds() {
        let ch = [AbsChapter(id: 0, start: 0, end: 60, title: "One"),
                  AbsChapter(id: 1, start: 60, end: 0, title: "Two"),
                  AbsChapter(id: 2, start: 200, end: 0, title: "Three")]
        XCTAssertEqual(BookMath.chapterEnd(ch, 0, total: 450), 60)
        XCTAssertEqual(BookMath.chapterEnd(ch, 1, total: 450), 200)
        XCTAssertEqual(BookMath.chapterEnd(ch, 2, total: 450), 450)
    }

    func testChapterTicksSkipTheEdges() {
        let ch = [AbsChapter(id: 0, start: 0, end: 100, title: "One"),
                  AbsChapter(id: 1, start: 100, end: 300, title: "Two"),
                  AbsChapter(id: 2, start: 300, end: 400, title: "Three"),
                  AbsChapter(id: 3, start: 400, end: 400, title: "Past the end")]
        XCTAssertEqual(BookMath.chapterTicks(ch, total: 400), [0.25, 0.75])
        XCTAssertEqual(BookMath.chapterTicks(ch, total: 0), [])
    }

    func testScrubMovesByDragAndStaysInTheBook() {
        // Half the bar's width is half the book, from wherever playback was.
        XCTAssertEqual(BookMath.scrub(from: 100, dragged: 150, width: 300, total: 1000), 600)
        XCTAssertEqual(BookMath.scrub(from: 100, dragged: -150, width: 300, total: 1000), 0)
        XCTAssertEqual(BookMath.scrub(from: 900, dragged: 150, width: 300, total: 1000), 1000)
        XCTAssertEqual(BookMath.scrub(from: 100, dragged: 50, width: 0, total: 1000), 100)
    }

    func testChapterCount() {
        XCTAssertEqual(BookMath.chapterCount(1), "1 chapter")
        XCTAssertEqual(BookMath.chapterCount(12), "12 chapters")
    }

    func testFormat() {
        XCTAssertEqual(BookMath.format(5), "0:05")
        XCTAssertEqual(BookMath.format(65), "1:05")
        XCTAssertEqual(BookMath.format(3725), "1:02:05")
        XCTAssertEqual(BookMath.format(.nan), "0:00")
    }
}
