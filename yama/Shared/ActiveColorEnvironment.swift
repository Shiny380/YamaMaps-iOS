import SwiftUI

private struct ActiveColorEnvironmentKey: EnvironmentKey {
    static let defaultValue = AppTheme.defaultActiveColor
}

extension EnvironmentValues {
    var appActiveColor: Color {
        get { self[ActiveColorEnvironmentKey.self] }
        set { self[ActiveColorEnvironmentKey.self] = newValue }
    }
}
