import SwiftUI
import Testing
@testable import yama

@MainActor
struct AppThemeTests {
    @Test func defaultActiveColorMatchesAndroidTealPreset() {
        #expect(UIColor(AppTheme.defaultActiveColor).hexRGB == 0x00897B)
    }

    @Test func chromeDarkGrayMatchesAndroidAppDarkGray() {
        #expect(UIColor(AppTheme.chromeDarkGray).hexRGB == 0x2B2F36)
    }
}

private extension UIColor {
    var hexRGB: Int {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (Int(round(red * 255)) << 16) | (Int(round(green * 255)) << 8) | Int(round(blue * 255))
    }
}
