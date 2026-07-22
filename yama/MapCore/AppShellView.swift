import SwiftUI

@MainActor
struct AppShellView: View {
    @State private var controller: MapShellController
    private let pendingExternalOpenURL: URL?
    private let onConsumePendingExternalOpenURL: () -> Void
    private let onSubmitFeedback: (String?, String?, String) async throws -> Void
    private let onSignOut: () async -> Void

    init(
        user: User,
        unauthorizedNotifier: UnauthorizedNotifier,
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {},
        onSubmitFeedback: @escaping (String?, String?, String) async throws -> Void,
        onSignOut: @escaping () async -> Void
    ) {
        _controller = State(
            initialValue: MapShellController(
                user: user,
                unauthorizedNotifier: unauthorizedNotifier
            )
        )
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
        self.onSubmitFeedback = onSubmitFeedback
        self.onSignOut = onSignOut
    }

    var body: some View {
        AppShellRouteHostView(
            controller: controller,
            pendingExternalOpenURL: pendingExternalOpenURL,
            onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL,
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
    let pendingExternalOpenURL: URL?
    let onConsumePendingExternalOpenURL: () -> Void
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
    let onSignOut: () async -> Void

    private var shouldShowIntroductionDialog: Bool {
        shouldRenderIntroductionDialog(
            showIntroductionDialog: controller.showsIntroductionDialog,
            hasExternalConfirm: controller.showsExternalFileOpenConfirmDialog,
            hasCanvasCloseDialog: false,
            hasCanvasSaveDialog: false
        )
    }

    private var isShowingExternalFileOpenNotice: Binding<Bool> {
        Binding(
            get: { controller.externalFileOpenNotice != nil },
            set: { if !$0 { controller.dismissExternalFileOpenNotice() } }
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
        .task(id: pendingExternalOpenURL) {
            guard let pendingExternalOpenURL else {
                return
            }
            controller.handleIncomingExternalFileOpen(url: pendingExternalOpenURL)
            onConsumePendingExternalOpenURL()
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { shouldShowIntroductionDialog },
                set: { _ in }
            )
        ) {
            IntroductionDialogView(
                isCompleting: controller.isCompletingIntroduction,
                onDone: controller.completeIntroduction
            )
        }
        .alert(
            controller.activeExternalFileOpenRequest.map {
                "Open \($0.displayName ?? externalFileOpenDisplayLabel($0.kind))?"
            } ?? "Open file?",
            isPresented: Binding(
                get: { controller.showsExternalFileOpenConfirmDialog },
                set: { if !$0 { controller.dismissPendingExternalFileOpenRequest() } }
            ),
            presenting: controller.activeExternalFileOpenRequest
        ) { _ in
            Button("Cancel", role: .cancel) {
                controller.dismissPendingExternalFileOpenRequest()
            }
            Button("Open") {
                controller.acceptPendingExternalFileOpenRequest()
            }
        } message: { request in
            Text("File type: \(externalFileOpenDisplayLabel(request.kind))")
        }
        .alert("File Open", isPresented: isShowingExternalFileOpenNotice) {
            Button("OK", role: .cancel) {
                controller.dismissExternalFileOpenNotice()
            }
        } message: {
            Text(controller.externalFileOpenNotice ?? "")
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
            onConfirmPendingCanvasClose: controller.confirmPendingCanvasClose,
            onDismissPendingCanvasClose: controller.dismissPendingCanvasClose,
            onHidePendingCanvasCloseDialog: controller.hidePendingCanvasCloseDialog,
            onSetDrawingCanvasVisible: controller.setDrawingCanvasVisible,
            onSetDisplayedRouteVisible: controller.setDisplayedRouteVisible,
            onLoadSavedCanvas: controller.loadSavedCanvasIntoActiveSession,
            onDeleteSavedCanvas: controller.deleteSavedCanvas,
            onSaveActiveCanvas: controller.saveActiveCanvas,
            onApplyDraftCanvasInfo: controller.applyDraftCanvasInfo,
            onUpdateSavedCanvasInfo: controller.updateSavedCanvasInfo,
            onImportGeoJSONCanvas: controller.importGeoJSONCanvas,
            pendingExternalFileOpenRequest: controller.confirmedExternalFileOpenRequest,
            onConsumePendingExternalFileOpenRequest: controller.consumeConfirmedExternalFileOpenRequestIfMatching,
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
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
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

            LibraryScreenView(controller: controller)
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
