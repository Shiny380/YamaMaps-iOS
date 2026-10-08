import Foundation

struct MainMenuTabPresentation: Equatable, Sendable {
    let title: String
    let systemImage: String
    let placeholderMessage: String?
}

extension MainMenuTab {
    var presentation: MainMenuTabPresentation {
        switch self {
        case .regions:
            MainMenuTabPresentation(
                title: "Regions",
                systemImage: "globe.badge.magnifyingglass",
                placeholderMessage: nil
            )
        case .library:
            MainMenuTabPresentation(
                title: "Library",
                systemImage: "books.vertical",
                placeholderMessage: nil
            )
        case .map:
            MainMenuTabPresentation(
                title: "Map",
                systemImage: "map.fill",
                placeholderMessage: nil
            )
        case .community:
            MainMenuTabPresentation(
                title: "Community",
                systemImage: "person.3",
                placeholderMessage: nil
            )
        case .profile:
            MainMenuTabPresentation(
                title: "Profile",
                systemImage: "person.crop.circle",
                placeholderMessage: nil
            )
        }
    }
}
