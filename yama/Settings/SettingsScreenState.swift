import SwiftUI

enum ActiveColorPreset: String, CaseIterable, Equatable, Sendable, Codable {
    case teal
    case skyBlue
    case forestGreen
    case lightGreen
    case darkOrange
    case red

    var title: String {
        switch self {
        case .teal:
            "Default"
        case .skyBlue:
            "Sky blue"
        case .forestGreen:
            "Forest green"
        case .lightGreen:
            "Light green"
        case .darkOrange:
            "Dark orange"
        case .red:
            "Red"
        }
    }

    var color: Color {
        switch self {
        case .skyBlue:
            AppTheme.activeSkyBlue
        case .teal:
            AppTheme.activeTeal
        case .forestGreen:
            AppTheme.activeForestGreen
        case .lightGreen:
            AppTheme.activeLightGreen
        case .darkOrange:
            AppTheme.activeDarkOrange
        case .red:
            AppTheme.activeRed
        }
    }
}

struct SettingsScreenState: Equatable, Sendable {
    let userID: String?
    let userEmail: String?
    let actionDockSide: MapActionDockSide
    let activeColorPreset: ActiveColorPreset
    let currentServerBaseURL: String
    let showsDebugServerOverride: Bool

    init(
        userID: String?,
        userEmail: String?,
        actionDockSide: MapActionDockSide = .bottomRight,
        activeColorPreset: ActiveColorPreset = .teal,
        currentServerBaseURL: String,
        showsDebugServerOverride: Bool
    ) {
        self.userID = userID
        self.userEmail = userEmail
        self.actionDockSide = actionDockSide
        self.activeColorPreset = activeColorPreset
        self.currentServerBaseURL = currentServerBaseURL
        self.showsDebugServerOverride = showsDebugServerOverride
    }

    func settingActionDockSide(_ actionDockSide: MapActionDockSide) -> SettingsScreenState {
        SettingsScreenState(
            userID: userID,
            userEmail: userEmail,
            actionDockSide: actionDockSide,
            activeColorPreset: activeColorPreset,
            currentServerBaseURL: currentServerBaseURL,
            showsDebugServerOverride: showsDebugServerOverride
        )
    }

    func settingActiveColorPreset(_ activeColorPreset: ActiveColorPreset) -> SettingsScreenState {
        SettingsScreenState(
            userID: userID,
            userEmail: userEmail,
            actionDockSide: actionDockSide,
            activeColorPreset: activeColorPreset,
            currentServerBaseURL: currentServerBaseURL,
            showsDebugServerOverride: showsDebugServerOverride
        )
    }

    func settingCurrentServerBaseURL(_ currentServerBaseURL: String) -> SettingsScreenState {
        SettingsScreenState(
            userID: userID,
            userEmail: userEmail,
            actionDockSide: actionDockSide,
            activeColorPreset: activeColorPreset,
            currentServerBaseURL: currentServerBaseURL,
            showsDebugServerOverride: showsDebugServerOverride
        )
    }
}
