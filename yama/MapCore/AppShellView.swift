import SwiftUI

@MainActor
struct AppShellView: View {
    @State private var controller: MapShellController
    private let onSubmitFeedback: (String, String?, String?, String) async throws -> Void
    private let onSignOut: () async -> Void

    init(
        user: User,
        unauthorizedNotifier: UnauthorizedNotifier,
        onSubmitFeedback: @escaping (String, String?, String?, String) async throws -> Void,
        onSignOut: @escaping () async -> Void
    ) {
        _controller = State(
            initialValue: MapShellController(
                user: user,
                unauthorizedNotifier: unauthorizedNotifier
            )
        )
        self.onSubmitFeedback = onSubmitFeedback
        self.onSignOut = onSignOut
    }

    var body: some View {
        AppShellRouteHostView(
            controller: controller,
            onSubmitFeedback: onSubmitFeedback,
            onSignOut: onSignOut
        )
        .tint(controller.settingsState.activeColorPreset.color)
        .task {
            await controller.loadServerDataIfNeeded()
        }
    }
}

@MainActor
private struct AppShellRouteHostView: View {
    let controller: MapShellController
    let onSubmitFeedback: (String, String?, String?, String) async throws -> Void
    let onSignOut: () async -> Void

    private var shouldShowIntroductionDialog: Bool {
        shouldRenderIntroductionDialog(
            showIntroductionDialog: controller.showsIntroductionDialog,
            hasExternalConfirm: false,
            hasCanvasCloseDialog: false,
            hasCanvasSaveDialog: false
        )
    }

    var body: some View {
        NavigationStack {
            switch controller.activeShellRoute {
            case .mainMenu:
                MainMenuShellView(
                    controller: controller,
                    onSubmitFeedback: onSubmitFeedback,
                    onSignOut: onSignOut
                )
            case .map:
                MapScreenRouteView(controller: controller)
            }
        }
        .overlay {
            if shouldShowIntroductionDialog {
                IntroductionDialogView(
                    isCompleting: controller.isCompletingIntroduction,
                    onDone: controller.completeIntroduction
                )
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
            drawingCanvasSession: controller.drawingCanvasSession,
            savedCanvases: controller.savedCanvases,
            selectedOnlineRegion: controller.selectedOnlineRegion,
            currentUserID: controller.user.id,
            rootAvailableRegion: controller.rootNavRegion,
            offlineRegions: controller.offlineRegions,
            currentAllowLayering: controller.currentAllowLayering,
            selectionColor: controller.settingsState.activeColorPreset.color,
            onBack: controller.returnToMainMenuFromMap,
            onPresentSheet: controller.presentSheet,
            onPresentDialog: controller.presentDialog,
            onBaseMapSelected: controller.selectBaseMapStyle,
            onLayerVisibilityChange: controller.updateActiveLayerVisibility,
            onLayerOpacityChange: controller.updateActiveLayerOpacity,
            onAllowLayeringChange: controller.updateActiveAllowLayering,
            onActivityStateChange: controller.changeActivityState,
            onBeginDrawing: controller.beginDrawingForSelectedRegion,
            onRequestCloseDrawing: controller.requestCloseDrawingIfDirty,
            onLoadSavedCanvas: controller.loadSavedCanvasIntoActiveSession,
            onDeleteSavedCanvas: controller.deleteSavedCanvas,
            onSaveActiveCanvas: controller.saveActiveCanvas,
            onApplyDraftCanvasInfo: controller.applyDraftCanvasInfo,
            onUpdateSavedCanvasInfo: controller.updateSavedCanvasInfo,
            onImportGeoJSONCanvas: controller.importGeoJSONCanvas,
            onCreateOfflineRegion: controller.createOfflineRegionFromMap,
            onOpenOnlineRegion: controller.openOnlineRegionFromRegions,
            onOpenOfflineRegion: controller.openOfflineRegionFromRegions,
            onOpenRegionByID: controller.openRegionByID,
            onShowRoute: controller.showRoute,
            onClearDisplayedRoute: controller.clearDisplayedRoute,
            onQueuePendingRouteDisplay: controller.queuePendingRouteDisplay,
            onConsumeResolvedOpenAction: controller.consumeResolvedOpenAction,
            onStyleLoaded: controller.handleActiveStyleLoaded
        )
    }
}

@MainActor
private struct MainMenuShellView: View {
    let controller: MapShellController
    let onSubmitFeedback: (String, String?, String?, String) async throws -> Void
    let onSignOut: () async -> Void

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

            SettingsScreenView(
                state: controller.settingsState,
                onSubmitFeedback: onSubmitFeedback,
                onActionDockSideChange: controller.setActionDockSide,
                onActiveColorPresetChange: controller.setActiveColorPreset,
                onApplyServerBaseURL: controller.applyDebugServerBaseURLOverride,
                onResetServerBaseURL: controller.resetDebugServerBaseURLOverride,
                onResetIntroduction: controller.resetIntroduction,
                onSignOut: onSignOut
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
