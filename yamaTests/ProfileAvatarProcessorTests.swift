import CoreGraphics
import Testing
@testable import yama

struct ProfileAvatarProcessorTests {
    @Test func smallImageKeepsItsSize() {
        #expect(
            profileAvatarTargetSize(width: 800, height: 600) ==
                CGSize(width: 800, height: 600)
        )
    }

    @Test func landscapeImageScalesToMaximumDimension() {
        #expect(
            profileAvatarTargetSize(width: 4000, height: 2000) ==
                CGSize(width: 1024, height: 512)
        )
    }

    @Test func portraitImageScalesToMaximumDimension() {
        #expect(
            profileAvatarTargetSize(width: 1500, height: 3000) ==
                CGSize(width: 512, height: 1024)
        )
    }
}
