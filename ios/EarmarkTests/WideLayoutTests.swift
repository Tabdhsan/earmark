import XCTest
@testable import Earmark

/// Sizes are the room inside the safe area, from the iPhone Duo (folded 466x678, unfolded 951x669) and an iPhone 18 Pro.
final class WideLayoutTests: XCTestCase {
    private func arrangement(_ w: CGFloat, _ h: CGFloat, chapters: Bool = true) -> PlayerArrangement {
        WideLayout.player(in: CGSize(width: w, height: h), hasChapters: chapters)
    }

    func testUnfoldedShowsChaptersNextToThePlayer() {
        XCTAssertEqual(arrangement(843, 611), .chaptersBeside)
        XCTAssertEqual(arrangement(621, 893), .chaptersBelow)
    }

    func testRegularPhonesKeepTheChapterSheet() {
        XCTAssertEqual(arrangement(382, 636), .stacked) // Duo, folded
        XCTAssertEqual(arrangement(402, 780), .stacked) // iPhone 18 Pro
        XCTAssertEqual(arrangement(750, 381), .coverBeside) // iPhone 18 Pro on its side
        XCTAssertEqual(arrangement(594, 432), .coverBeside) // Duo, folded, on its side
    }

    func testTextColumnIsCappedOnlyOnTheUnfoldedDuoUpright() {
        XCTAssertEqual(WideLayout.columnWidth(in: CGSize(width: 669, height: 835)), 560)
        XCTAssertEqual(WideLayout.columnWidth(in: CGSize(width: 669, height: 740)), 560) // with the mini player
        XCTAssertEqual(WideLayout.columnWidth(in: CGSize(width: 402, height: 780)), .infinity)
        XCTAssertEqual(WideLayout.columnWidth(in: CGSize(width: 750, height: 381)), .infinity)
    }

    func testBooksWithoutChaptersGetNoEmptyList() {
        XCTAssertEqual(arrangement(843, 611, chapters: false), .coverBeside)
        XCTAssertEqual(arrangement(621, 893, chapters: false), .stacked)
    }

    // Half folded, the Duo's crease covers x 455.5 to 495.5 of 951. The status strip insets one side only.
    func testTheGapSitsOnTheCrease() {
        XCTAssertEqual(WideLayout.firstHalf(of: 867, before: 0, after: 84), 455.5)
        XCTAssertEqual(WideLayout.firstHalf(of: 867, before: 84, after: 0), 371.5)
        XCTAssertEqual(WideLayout.firstHalf(of: 20, before: 0, after: 0), 0)
    }

    func testOnlyTheUnfoldedWindowGetsALargePlayerSheet() {
        XCTAssertEqual(WideLayout.playerSheet(window: CGSize(width: 951, height: 669)), CGSize(width: 903, height: 621))
        XCTAssertEqual(WideLayout.playerSheet(window: CGSize(width: 669, height: 951)), CGSize(width: 621, height: 903))
        XCTAssertNil(WideLayout.playerSheet(window: CGSize(width: 466, height: 678)))
        XCTAssertNil(WideLayout.playerSheet(window: CGSize(width: 874, height: 402)))
    }
}
