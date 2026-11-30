import CoreGraphics
import Testing

@testable import MaintenanceWatcher

@Suite("Popover layout")
struct PopoverLayoutTests {
    @Test("the scrolling part takes three quarters of the screen, less the fixed parts")
    func followsTheScreen() {
        #expect(PopoverLayout.scrollHeight(screenHeight: 1000) == 600)
        #expect(PopoverLayout.scrollHeight(screenHeight: 1415) == 911)
    }

    @Test("a small or unknown screen still shows about ten rows")
    func neverBelowTheMinimum() {
        #expect(PopoverLayout.scrollHeight(screenHeight: 600) == 400)
        #expect(PopoverLayout.scrollHeight(screenHeight: nil) == 400)
    }

    @Test("the popover is wide enough for long package names")
    func width() {
        #expect(PopoverLayout.width == 560)
    }
}
