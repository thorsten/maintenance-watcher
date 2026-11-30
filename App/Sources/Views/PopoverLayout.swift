import CoreGraphics

/// The size of the popover: a fixed width, and a height that follows the screen it opens on.
enum PopoverLayout {
    /// Wide enough for a long package name next to its badges.
    static let width: CGFloat = 560

    /// Header, filter bar and footer around the scrolling part.
    private static let chrome: CGFloat = 150
    private static let screenShare: CGFloat = 0.75
    private static let minimumScrollHeight: CGFloat = 400

    /// The greatest height of the scrolling part (the list, or the settings): the popover may take three
    /// quarters of the screen's usable height, and never less than about ten rows. Content that needs
    /// less stays smaller; content that needs more scrolls.
    static func scrollHeight(screenHeight: CGFloat?) -> CGFloat {
        guard let screenHeight else { return minimumScrollHeight }
        return max(minimumScrollHeight, (screenHeight * screenShare - chrome).rounded(.down))
    }
}
