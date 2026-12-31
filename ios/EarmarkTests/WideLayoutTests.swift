import XCTest
@testable import Earmark

/// Sizes are the room inside the safe area, from the iPhone Duo (folded 466x678, unfolded 951x669) and an iPhone 18 Pro.
final class WideLayoutTests: XCTestCase {
    private func arrangement(_ w: CGFloat, _ h: CGFloat, chapters: Bool = true) -> PlayerArrangement {
        WideLayout.player(in: CGSize(width: w, height: h), hasChapters: chapters)
    }

    func testUnfoldedShowsChaptersNextToThePlayer() {
        XCTAssertEqual(arrangement(867, 635), .chaptersBeside)
        XCTAssertEqual(arrangement(669, 835), .chaptersBelow)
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
        XCTAssertEqual(arrangement(867, 635, chapters: false), .coverBeside)
        XCTAssertEqual(arrangement(669, 835, chapters: false), .stacked)
    }

    // Half folded, the Duo's crease covers x 455.5 to 495.5 of 951. The status strip insets one side only.
    func testTheGapSitsOnTheCrease() {
        XCTAssertEqual(WideLayout.firstHalf(of: 867, before: 0, after: 84), 455.5)
        XCTAssertEqual(WideLayout.firstHalf(of: 867, before: 84, after: 0), 371.5)
        XCTAssertEqual(WideLayout.firstHalf(of: 20, before: 0, after: 0), 0)
    }

    func testOnlyTheUnfoldedDuoCountsAsUnfolded() {
        XCTAssertTrue(WideLayout.isUnfolded(window: CGSize(width: 951, height: 669)))
        XCTAssertTrue(WideLayout.isUnfolded(window: CGSize(width: 669, height: 951)))
        XCTAssertFalse(WideLayout.isUnfolded(window: CGSize(width: 466, height: 678)))
        XCTAssertFalse(WideLayout.isUnfolded(window: CGSize(width: 874, height: 402)))
        XCTAssertFalse(WideLayout.isUnfolded(window: CGSize(width: 469, height: 669))) // half of a split screen
    }
}
