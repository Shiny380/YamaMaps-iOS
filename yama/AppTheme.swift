import SwiftUI

struct AppTheme {
    static let activeSkyBlue = Color(red: 47 / 255, green: 128 / 255, blue: 237 / 255)
    static let activeTeal = Color(red: 0 / 255, green: 137 / 255, blue: 123 / 255)
    static let activeForestGreen = Color(red: 46 / 255, green: 125 / 255, blue: 50 / 255)
    static let activeLightGreen = Color(red: 102 / 255, green: 187 / 255, blue: 106 / 255)
    static let activeDarkOrange = Color(red: 239 / 255, green: 108 / 255, blue: 0 / 255)
    static let activeRed = Color(red: 198 / 255, green: 40 / 255, blue: 40 / 255)

    // Android source of truth: AppDarkGray = #2B2F36 and default active preset TEAL.
    static let defaultActiveColor = activeTeal
    static let chromeDarkGray = Color(red: 43 / 255, green: 47 / 255, blue: 54 / 255)
}
