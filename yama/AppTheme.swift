import SwiftUI
import UIKit

struct AppTheme {
    static let activeSkyBlue = Color(red: 47 / 255, green: 128 / 255, blue: 237 / 255)
    static let activeTeal = Color(red: 0 / 255, green: 137 / 255, blue: 123 / 255)
    static let activeForestGreen = Color(red: 46 / 255, green: 125 / 255, blue: 50 / 255)
    static let activeLightGreen = Color(red: 102 / 255, green: 187 / 255, blue: 106 / 255)
    static let activeDarkOrange = Color(red: 239 / 255, green: 108 / 255, blue: 0 / 255)
    static let activeRed = Color(red: 198 / 255, green: 40 / 255, blue: 40 / 255)

    // Android source of truth: AppDarkGray = #2B2F36, AppLightGray = #E7E9EE,
    // and default active preset TEAL.
    static let defaultActiveColor = activeTeal
    static let chromeDarkGray = Color(red: 43 / 255, green: 47 / 255, blue: 54 / 255)
    static let chromeLightGray = Color(red: 231 / 255, green: 233 / 255, blue: 238 / 255)
    static let chromeSecondary = dynamicColor(
        dark: UIColor(red: 43 / 255, green: 47 / 255, blue: 54 / 255, alpha: 1),
        light: UIColor(red: 231 / 255, green: 233 / 255, blue: 238 / 255, alpha: 1)
    )
    static let chromeOverlayBackground = dynamicColor(
        dark: UIColor(red: 43 / 255, green: 47 / 255, blue: 54 / 255, alpha: 0.92),
        light: UIColor(red: 231 / 255, green: 233 / 255, blue: 238 / 255, alpha: 0.92)
    )
    static let chromePrimary = dynamicColor(
        dark: .white,
        light: UIColor(red: 24 / 255, green: 28 / 255, blue: 34 / 255, alpha: 1)
    )
    static let chromeDisabled = dynamicColor(
        dark: UIColor(red: 211 / 255, green: 211 / 255, blue: 211 / 255, alpha: 1),
        light: UIColor(red: 112 / 255, green: 120 / 255, blue: 132 / 255, alpha: 1)
    )

    private static func dynamicColor(dark: UIColor, light: UIColor) -> Color {
        Color(
            uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? dark : light
            }
        )
    }
}
