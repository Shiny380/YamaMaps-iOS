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
                systemImage: "map",
                placeholderMessage: nil
            )
        case .library:
            MainMenuTabPresentation(
                title: "Library",
                systemImage: "books.vertical",
                placeholderMessage: "Library arrives in a later parity slice."
            )
        case .community:
            MainMenuTabPresentation(
                title: "Community",
                systemImage: "person.3",
                placeholderMessage: "Community features arrive in a later parity slice."
            )
        case .profile:
            MainMenuTabPresentation(
                title: "Profile",
                systemImage: "person.crop.circle",
                placeholderMessage: "Profile features arrive in a later parity slice."
            )
        case .settings:
            MainMenuTabPresentation(
                title: "Settings",
                systemImage: "gearshape",
                placeholderMessage: "Settings arrive in a later parity slice."
            )
        }
    }
}
