import UIKit

/// Touch feedback for things the listener does in the app. Call these from views, never from
/// Player: lock-screen controls, the sleep timer and playback itself must not buzz the phone.
@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    /// A button press: skip, next/previous chapter, letting go of a scrubber.
    static func tap() { light.impactOccurred() }
    /// Something bigger: play/pause, jumping to a chapter.
    static func press() { medium.impactOccurred() }
    /// Picking a value, or crossing a chapter mark while scrubbing.
    static func tick() { selection.selectionChanged() }
}
