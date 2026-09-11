import SwiftUI

enum ActiveColorPreset: String, CaseIterable, Equatable, Sendable, Codable {
    case teal, skyBlue, forestGreen, lightGreen, darkOrange, red

    var title: String {
        switch self {
        case .teal: "Default"
        case .skyBlue: "Sky blue"
        case .forestGreen: "Forest green"
        case .lightGreen: "Light green"
        case .darkOrange: "Dark orange"
        case .red: "Red"
        }
    }

    var color: Color {
        switch self {
        case .skyBlue: AppTheme.activeSkyBlue
        case .teal: AppTheme.activeTeal
        case .forestGreen: AppTheme.activeForestGreen
        case .lightGreen: AppTheme.activeLightGreen
        case .darkOrange: AppTheme.activeDarkOrange
        case .red: AppTheme.activeRed
        }
    }
}

struct SettingsScreenState: Equatable, Sendable {
    let userID: String?
    let userEmail: String?
    let actionDockSide: MapActionDockSide
    let activeColorPreset: ActiveColorPreset
    let automaticActivitySync: Bool
    let currentServerBaseURL: String
    let showsDebugServerOverride: Bool

    init(userID: String?, userEmail: String?, actionDockSide: MapActionDockSide = .bottomRight, activeColorPreset: ActiveColorPreset = .teal, automaticActivitySync: Bool = false, currentServerBaseURL: String, showsDebugServerOverride: Bool) {
        self.userID = userID
        self.userEmail = userEmail
        self.actionDockSide = actionDockSide
        self.activeColorPreset = activeColorPreset
        self.automaticActivitySync = automaticActivitySync
        self.currentServerBaseURL = currentServerBaseURL
        self.showsDebugServerOverride = showsDebugServerOverride
    }

    func settingActionDockSide(_ value: MapActionDockSide) -> SettingsScreenState { updated(actionDockSide: value) }
    func settingActiveColorPreset(_ value: ActiveColorPreset) -> SettingsScreenState { updated(activeColorPreset: value) }
    func settingAutomaticActivitySync(_ value: Bool) -> SettingsScreenState { updated(automaticActivitySync: value) }
    func settingCurrentServerBaseURL(_ value: String) -> SettingsScreenState { updated(currentServerBaseURL: value) }

    private func updated(actionDockSide: MapActionDockSide? = nil, activeColorPreset: ActiveColorPreset? = nil, automaticActivitySync: Bool? = nil, currentServerBaseURL: String? = nil) -> SettingsScreenState {
        SettingsScreenState(userID: userID, userEmail: userEmail, actionDockSide: actionDockSide ?? self.actionDockSide, activeColorPreset: activeColorPreset ?? self.activeColorPreset, automaticActivitySync: automaticActivitySync ?? self.automaticActivitySync, currentServerBaseURL: currentServerBaseURL ?? self.currentServerBaseURL, showsDebugServerOverride: showsDebugServerOverride)
    }
}
