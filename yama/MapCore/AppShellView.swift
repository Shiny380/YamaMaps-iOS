import SwiftUI

@MainActor
struct AppShellView: View {
    @State private var controller: MapShellController

    init(user: User, unauthorizedNotifier: UnauthorizedNotifier) {
        _controller = State(
            initialValue: MapShellController(
                user: user,
                unauthorizedNotifier: unauthorizedNotifier
            )
        )
    }

    var body: some View {
        AppShellRouteHostView(controller: controller)
            .task {
                await controller.loadServerDataIfNeeded()
            }
    }
}

@MainActor
private struct AppShellRouteHostView: View {
    let controller: MapShellController

    var body: some View {
        NavigationStack {
            switch controller.activeShellRoute {
            case .mainMenu:
                MainMenuShellView(controller: controller)
            case .map:
                MapScreenRouteView(controller: controller)
            }
        }
    }
}

@MainActor
private struct MapScreenRouteView: View {
    let controller: MapShellController

    var body: some View {
        MapScreenView(
            input: controller.sceneInput,
            selectedOnlineRegion: controller.selectedOnlineRegion,
            currentAllowLayering: controller.currentAllowLayering,
            onBack: controller.returnToMainMenuFromMap,
            onPresentSheet: controller.presentSheet,
            onBaseMapSelected: controller.selectBaseMapStyle,
            onLayerVisibilityChange: controller.updateActiveLayerVisibility,
            onLayerOpacityChange: controller.updateActiveLayerOpacity,
            onAllowLayeringChange: controller.updateActiveAllowLayering,
            onStyleLoaded: controller.handleActiveStyleLoaded
        )
    }
}

@MainActor
private struct MainMenuShellView: View {
    let controller: MapShellController

    private var selectedTab: Binding<MainMenuTab> {
        Binding(
            get: { controller.selectedMainMenuTab },
            set: { controller.selectMainMenuTab($0) }
        )
    }

    var body: some View {
        TabView(selection: selectedTab) {
            RegionsScreenView(controller: controller)
            .tabItem {
                Label(MainMenuTab.regions.presentation.title, systemImage: MainMenuTab.regions.presentation.systemImage)
            }
            .tag(MainMenuTab.regions)

            PlaceholderFeatureScreen(
                title: MainMenuTab.library.presentation.title,
                systemImage: MainMenuTab.library.presentation.systemImage,
                message: MainMenuTab.library.presentation.placeholderMessage ?? ""
            )
            .tabItem {
                Label(MainMenuTab.library.presentation.title, systemImage: MainMenuTab.library.presentation.systemImage)
            }
            .tag(MainMenuTab.library)

            PlaceholderFeatureScreen(
                title: MainMenuTab.community.presentation.title,
                systemImage: MainMenuTab.community.presentation.systemImage,
                message: MainMenuTab.community.presentation.placeholderMessage ?? ""
            )
            .tabItem {
                Label(MainMenuTab.community.presentation.title, systemImage: MainMenuTab.community.presentation.systemImage)
            }
            .tag(MainMenuTab.community)

            PlaceholderFeatureScreen(
                title: MainMenuTab.profile.presentation.title,
                systemImage: MainMenuTab.profile.presentation.systemImage,
                message: MainMenuTab.profile.presentation.placeholderMessage ?? ""
            )
            .tabItem {
                Label(MainMenuTab.profile.presentation.title, systemImage: MainMenuTab.profile.presentation.systemImage)
            }
            .tag(MainMenuTab.profile)

            PlaceholderFeatureScreen(
                title: MainMenuTab.settings.presentation.title,
                systemImage: MainMenuTab.settings.presentation.systemImage,
                message: MainMenuTab.settings.presentation.placeholderMessage ?? ""
            )
            .tabItem {
                Label(MainMenuTab.settings.presentation.title, systemImage: MainMenuTab.settings.presentation.systemImage)
            }
            .tag(MainMenuTab.settings)
        }
    }
}

private extension RegionsTab {
    var title: String {
        switch self {
        case .online:
            "Online"
        case .offline:
            "Offline"
        }
    }
}
