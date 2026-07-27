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

    @Test func chromeLightGrayMatchesAndroidAppLightGray() {
        #expect(UIColor(AppTheme.chromeLightGray).hexRGB == 0xE7E9EE)
    }

    @Test func chromeOverlayBackgroundResolvesPerInterfaceStyle() {
        let lightColor = UIColor(AppTheme.chromeOverlayBackground).resolved(for: .light)
        let darkColor = UIColor(AppTheme.chromeOverlayBackground).resolved(for: .dark)

        #expect(lightColor.hexRGB == 0xE7E9EE)
        #expect(lightColor.alphaRounded == 0.92)
        #expect(darkColor.hexRGB == 0x2B2F36)
        #expect(darkColor.alphaRounded == 0.92)
    }

    @Test func chromeForegroundResolvesPerInterfaceStyle() {
        #expect(UIColor(AppTheme.chromePrimary).resolved(for: .light).hexRGB == 0x181C22)
        #expect(UIColor(AppTheme.chromePrimary).resolved(for: .dark).hexRGB == 0xFFFFFF)
    }

    @Test func chromeDisabledResolvesPerInterfaceStyle() {
        #expect(UIColor(AppTheme.chromeDisabled).resolved(for: .light).hexRGB == 0x707884)
        #expect(UIColor(AppTheme.chromeDisabled).resolved(for: .dark).hexRGB == 0xD3D3D3)
    }
}

private extension UIColor {
    func resolved(for style: UIUserInterfaceStyle) -> UIColor {
        resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    var hexRGB: Int {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (Int(round(red * 255)) << 16) | (Int(round(green * 255)) << 8) | Int(round(blue * 255))
    }

    var alphaRounded: CGFloat {
        var alpha: CGFloat = 0
        getRed(nil, green: nil, blue: nil, alpha: &alpha)
        return (alpha * 100).rounded() / 100
    }
}
