import SwiftUI

/// How the player arranges itself in the room it gets.
enum PlayerArrangement {
    /// Cover, titles, controls in one column; chapters open in a sheet. Any phone held upright.
    case stacked
    /// Cover on the left, controls on the right; chapters open in a sheet. A phone on its side.
    case coverBeside
    /// Player on the left half, chapter list on the right half. The Duo unfolded, sideways.
    case chaptersBeside
    /// Player on the top half, chapter list on the bottom half. The Duo unfolded, upright.
    case chaptersBelow

    var showsChapters: Bool { self == .chaptersBeside || self == .chaptersBelow }
}

/// Layout math for wide screens. It works from the size of the window or the room a view gets, never
/// from the device model or its orientation. The unfolded Duo is 951x669 pt sideways and creases down the middle, so two halves
/// meet in the middle with a gap as wide as the crease.
enum WideLayout {
    /// The crease is 40 pt wide while the Duo is half folded.
    static let gap: CGFloat = 40

    /// Room for two halves next to each other. The height rules out regular phones on their side.
    static func fitsHalvesBeside(_ size: CGSize) -> Bool {
        size.width >= 700 && size.height >= 440 && size.width > size.height
    }

    /// Widest a single column of text and rows gets: capped on the Duo unfolded upright, free on phones.
    static func columnWidth(in size: CGSize) -> CGFloat {
        size.width >= 600 && size.height > size.width ? 560 : .infinity
    }

    static func player(in size: CGSize, hasChapters: Bool) -> PlayerArrangement {
        // The player's controls can't scroll when it has only half the width, so they need the height.
        if hasChapters && fitsHalvesBeside(size) && size.height >= 500 { return .chaptersBeside }
        if hasChapters && size.width >= 560 && size.height >= 750 { return .chaptersBelow }
        return size.width >= 560 && size.width > size.height ? .coverBeside : .stacked
    }

    /// Length of the first half so that the gap sits in the middle of the whole view. `length` is the
    /// room inside the safe area; `before` and `after` are the insets, which differ on the Duo.
    static func firstHalf(of length: CGFloat, before: CGFloat, after: CGFloat) -> CGFloat {
        max(0, (length + before + after) / 2 - before - gap / 2)
    }

    /// The Duo's inner screen, either way up. No other iPhone is this large on its short side.
    static func isUnfolded(window: CGSize) -> Bool { min(window.width, window.height) >= 600 }
}

extension GeometryProxy {
    /// Width of the left half and height of the top half, up to the gap in the middle.
    var leftHalf: CGFloat { WideLayout.firstHalf(of: size.width, before: safeAreaInsets.leading, after: safeAreaInsets.trailing) }
    var topHalf: CGFloat { WideLayout.firstHalf(of: size.height, before: safeAreaInsets.top, after: safeAreaInsets.bottom) }
}
