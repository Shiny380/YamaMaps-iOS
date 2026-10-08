import Foundation

enum MainMenuTab: String, Equatable, Hashable, Sendable, Codable {
    case regions
    case library
    case map
    case community
    case profile
}

enum RegionsTab: String, Equatable, Sendable, Codable {
    case online
    case offline
}

enum AppShellRoute: String, Equatable, Sendable, Codable {
    case mainMenu
    case map
}
