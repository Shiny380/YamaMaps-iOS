import CoreGraphics
import Testing
@testable import yama

@MainActor
struct MapChromeLayoutTests {
    @Test func bearingBoxLayoutMatchesAndroidSizingConstants() {
        #expect(MapChromeLayout.bearingBoxMinWidth == CGFloat(150))
        #expect(MapChromeLayout.bearingBoxHorizontalPadding == CGFloat(8))
        #expect(MapChromeLayout.bearingBoxVerticalPadding == CGFloat(6))
        #expect(MapChromeLayout.bearingBoxCornerRadius == CGFloat(20))
    }

    @Test func collapsedDockUsesEightPointVerticalSpacing() {
        #expect(MapChromeLayout.dockVerticalSpacing == CGFloat(8))
    }
}
