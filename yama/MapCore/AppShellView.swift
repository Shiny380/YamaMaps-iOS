import SwiftUI
import UIKit

@MainActor
struct AppShellView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: MapShellController
    @State private var announcementCoordinator: AnnouncementCoordinator
    private let communityMapOpenRouter: CommunityMapOpenRouter
    private let sessionHealth: AuthSessionHealth
    private let pendingExternalOpenURL: URL?
    private let onConsumePendingExternalOpenURL: () -> Void
    private let pendingGeoJSONShareLink: PendingGeoJSONShareLink?
    private let onConsumePendingGeoJSONShareLink: (PendingGeoJSONShareLink) -> Void
    private let onSubmitFeedback: (String?, String?, String) async throws -> Void
    private let onSignOut: () async -> Void

    init(
        user: User,
        sessionHealth: AuthSessionHealth,
        unauthorizedNotifier: UnauthorizedNotifier,
        communityMapOpenRouter: CommunityMapOpenRouter,
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {},
        pendingGeoJSONShareLink: PendingGeoJSONShareLink? = nil,
        onConsumePendingGeoJSONShareLink: @escaping (PendingGeoJSONShareLink) -> Void = { _ in },
        onSubmitFeedback: @escaping (String?, String?, String) async throws -> Void,
        onSignOut: @escaping () async -> Void
    ) {
        _controller = State(
            initialValue: MapShellController(
                user: user,
                unauthorizedNotifier: unauthorizedNotifier,
                communityMapOpenRouter: communityMapOpenRouter
            )
        )
        _announcementCoordinator = State(initialValue: AnnouncementCoordinator(userID: user.id))
        self.communityMapOpenRouter = communityMapOpenRouter
        self.sessionHealth = sessionHealth
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
        self.pendingGeoJSONShareLink = pendingGeoJSONShareLink
        self.onConsumePendingGeoJSONShareLink = onConsumePendingGeoJSONShareLink
        self.onSubmitFeedback = onSubmitFeedback
        self.onSignOut = onSignOut
    }

    var body: some View {
        AppShellRouteHostView(
            controller: controller,
            announcements: announcementCoordinator,
            sessionHealth: sessionHealth,
            pendingExternalOpenURL: pendingExternalOpenURL,
            onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL,
            pendingGeoJSONShareLink: pendingGeoJSONShareLink,
            onConsumePendingGeoJSONShareLink: onConsumePendingGeoJSONShareLink,
            onSubmitFeedback: onSubmitFeedback,
            onSignOut: onSignOut
        )
        .task {
            // Runs after the authenticated app shell has been constructed.
            await announcementCoordinator.start(sessionReady: sessionHealth == .healthy)
        }
        .tint(controller.settingsState.activeColorPreset.color)
        .environment(\.appActiveColor, controller.settingsState.activeColorPreset.color)
        .environment(\.publicProfileRepository, controller.publicProfileRepository)
        .task {
            communityMapOpenRouter.attachHandler(controller)
            controller.startSubscriptions()
            await controller.loadServerDataIfNeeded()
            controller.flushPendingCommunityMapOpenRequestIfPossible()
        }
        .onChange(of: sessionHealth) { previous, current in
            Task {
                await announcementCoordinator.updateSessionReady(current == .healthy)
                if didRecoverSession(from: previous, to: current) {
                    await controller.refreshEntitlementsAfterSessionRecovery()
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                return
            }
            Task {
                await announcementCoordinator.retryPendingAcknowledgementsOnForeground()
                await controller.refreshSubscriptionsOnForeground()
                await controller.refreshEntitlementsIfNeeded()
                await controller.reconcileActivityCloud()
                await controller.reconcileAutomaticActivitySync()
                await controller.refreshLibraryFromServerIfLoaded()
                if let pendingGeoJSONShareLink,
                   await controller.handlePendingGeoJSONShareLink(pendingGeoJSONShareLink) {
                    onConsumePendingGeoJSONShareLink(pendingGeoJSONShareLink)
                }
            }
        }
        .onDisappear {
            controller.stopSubscriptions()
            announcementCoordinator.stopMonitoring()
            communityMapOpenRouter.detachHandler(controller)
        }
    }
}

@MainActor
private struct AppShellRouteHostView: View {
    let controller: MapShellController
    @Bindable var announcements: AnnouncementCoordinator
    let sessionHealth: AuthSessionHealth
    let pendingExternalOpenURL: URL?
    let onConsumePendingExternalOpenURL: () -> Void
    let pendingGeoJSONShareLink: PendingGeoJSONShareLink?
    let onConsumePendingGeoJSONShareLink: (PendingGeoJSONShareLink) -> Void
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
    let onSignOut: () async -> Void

    private var isShowingExternalFileOpenNotice: Binding<Bool> {
        Binding(
            get: { controller.externalFileOpenNotice != nil },
            set: { if !$0 { controller.dismissExternalFileOpenNotice() } }
        )
    }

    private var canPresentAnnouncement: Bool {
        controller.selectedMainMenuTab != .map &&
            controller.proFeaturePrompt == nil &&
            controller.activeExternalFileOpenRequest == nil &&
            controller.tutorialCoordinator.activeTutorial == nil &&
            pendingExternalOpenURL == nil &&
            pendingGeoJSONShareLink == nil
    }

    private var isAnnouncementPresented: Binding<Bool> {
        Binding(
            get: {
                announcements.currentAnnouncement != nil && canPresentAnnouncement
            },
            set: { isPresented in
                // Hiding the sheet for another presentation or the Map tab
                // is not an explicit dismissal; keep the notice unread.
                if !isPresented, canPresentAnnouncement,
                   announcements.currentAnnouncement != nil {
                    announcements.dismiss()
                }
            }
        )
    }

    var body: some View {
        TutorialOverlayHost(coordinator: controller.tutorialCoordinator) {
            MainMenuShellView(
                controller: controller,
                sessionHealth: sessionHealth,
                canStartTutorials: announcements.canStartTutorials,
                onRefreshAnnouncements: { await announcements.refreshOnRegionsPull() },
                onSubmitFeedback: onSubmitFeedback,
                onSignOut: onSignOut
            )
        }
        .task(id: pendingExternalOpenURL) {
            guard let pendingExternalOpenURL else {
                return
            }
            controller.handleIncomingExternalFileOpen(url: pendingExternalOpenURL)
            onConsumePendingExternalOpenURL()
        }
        .task(id: pendingGeoJSONShareLink.map {
            "\($0.documentID)|\($0.token)|\(controller.rootNavRegion?.id ?? "pending")"
        }) {
            guard let pendingGeoJSONShareLink else {
                return
            }
            if await controller.handlePendingGeoJSONShareLink(pendingGeoJSONShareLink) {
                onConsumePendingGeoJSONShareLink(pendingGeoJSONShareLink)
            }
        }
        .sheet(isPresented: isAnnouncementPresented) {
            AnnouncementSheetView(coordinator: announcements)
        }
        .sheet(
            item: Binding(
                get: { controller.proFeaturePrompt },
                set: { if $0 == nil { controller.dismissProFeaturePrompt() } }
            )
        ) { prompt in
            ProFeaturePromptView(
                prompt: prompt,
                purchaseState: controller.subscriptionPurchaseState,
                subscriptionsEnabled: controller.areSubscriptionsEnabled,
                onSubscribe: {
                    Task { await controller.purchaseSubscription() }
                },
                onRestore: {
                    Task { await controller.restoreSubscription() }
                },
                onRetry: {
                    Task { await controller.retrySubscriptionVerification() }
                },
                onDismiss: controller.dismissProFeaturePrompt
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
        .alert(
            "Shared Plan",
            isPresented: Binding(
                get: { controller.shareLinkOpenNotice != nil },
                set: { if !$0 { controller.dismissShareLinkOpenNotice() } }
            )
        ) {
            Button("OK", role: .cancel) {
                controller.dismissShareLinkOpenNotice()
            }
        } message: {
            Text(controller.shareLinkOpenNotice ?? "")
        }
    }
}

@MainActor
private struct MapScreenRouteView: View {
    let controller: MapShellController
    let sessionHealth: AuthSessionHealth
    let isMapVisible: Bool

    var body: some View {
        let _ = controller.activityContentRevision
        MapScreenView(
            input: controller.sceneInput,
            sessionHealth: sessionHealth,
            isMapVisible: isMapVisible,
            drawingCanvasSession: controller.drawingCanvasSession,
            savedCanvases: controller.savedCanvases,
            cloudOnlyPlanRows: controller.cloudOnlyPlans(),
            cloudOnlyActivities: controller.cloudOnlyActivities(),
            selectedOnlineRegion: controller.selectedOnlineRegion,
            currentUserID: controller.user.id,
            rootAvailableRegion: controller.rootNavRegion,
            offlineRegions: controller.offlineRegions,
            currentAllowLayering: controller.currentAllowLayering,
            entitlements: controller.entitlements,
            selectionColor: controller.settingsState.activeColorPreset.color,
            onBack: controller.returnToMainMenuFromMap,
            onPresentSheet: controller.presentSheet,
            onPresentDialog: controller.presentDialog,
            onBaseMapSelected: controller.selectBaseMapStyle,
            onLayerVisibilityChange: controller.updateActiveLayerVisibility,
            onLayerOpacityChange: controller.updateActiveLayerOpacity,
            onAllowLayeringChange: controller.updateActiveAllowLayering,
            onLockedLayerTap: controller.presentProFeaturePrompt,
            onSharingProFeatureRequired: controller.presentProFeaturePrompt,
            onActivityStateChange: controller.changeActivityState,
            onRecordingChanged: { Task { await controller.queueAutomaticActivitySync() } },
            activitySyncStateForRecording: controller.activitySyncState,
            onActivitySyncAction: controller.performActivitySyncAction,
            onDeleteSavedRecording: controller.deleteSavedRecording,
            onBeginDrawing: controller.beginDrawingForSelectedRegion,
            onRequestCloseDrawing: controller.requestCloseDrawingIfDirty,
            onConfirmPendingCanvasClose: controller.confirmPendingCanvasClose,
            onDismissPendingCanvasClose: controller.dismissPendingCanvasClose,
            onHidePendingCanvasCloseDialog: controller.hidePendingCanvasCloseDialog,
            onSetDrawingCanvasVisible: controller.setDrawingCanvasVisible,
            onSetDisplayedRouteVisible: controller.setDisplayedRouteVisible,
            onLoadSavedCanvas: controller.loadSavedCanvasIntoActiveSession,
            onDeleteSavedCanvas: { canvas, deleteCloudCopy in
                try await controller.deleteSavedCanvas(canvas, deleteCloudCopy: deleteCloudCopy)
            },
            onOpenCloudPlan: { row in
                try await controller.openCloudPlanInMemory(row)
            },
            onRestoreCloudPlan: { row in
                try await controller.restoreCloudPlan(row.summary)
            },
            onOpenCloudActivity: { row in
                try await controller.openCloudActivityInMemory(row)
            },
            onRestoreRemoteActivity: controller.restoreRemoteActivity,
            onSaveCloudOnlyActivity: controller.saveCloudOnlyActivity,
            onSaveActiveCanvas: controller.saveActiveCanvas,
            onCreateCanvasCopy: controller.createCanvasCopy,
            onRefreshPlanSharing: controller.refreshPlanSharingState,
            onApplyDraftCanvasInfo: controller.applyDraftCanvasInfo,
            onUpdateSavedCanvasInfo: controller.updateSavedCanvasInfo,
            onManagedSavedCanvas: controller.applyManagedSavedCanvas,
            geoJSONSyncCoordinator: controller.geoJSONSyncCoordinator,
            geoJSONSharingDataSource: controller.geoJSONSharingDataSource,
            canvasPublishController: controller.canvasPublishController,
            planRegionResolver: controller.makePlanRegionResolver(),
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
            cachedProfileAvatarData: controller.cachedProfileAvatarData(path:),
            refreshProfileAvatarData: controller.refreshProfileAvatarData(path:),
            onStyleLoaded: controller.handleActiveStyleLoaded,
            onSaveCamera: controller.updateCamera
        )
    }
}

@MainActor
private struct MainMenuShellView: View {
    let controller: MapShellController
    let sessionHealth: AuthSessionHealth
    let canStartTutorials: Bool
    let onRefreshAnnouncements: @MainActor () async -> Void
    let onSubmitFeedback: (String?, String?, String) async throws -> Void
    let onSignOut: () async -> Void

    @State private var isProfileSettingsPresented = false
    @State private var toastMessage: String?

    private var selectedTab: Binding<MainMenuTab> {
        Binding(
            get: { controller.selectedMainMenuTab },
            set: { tab in
                controller.selectMainMenuTab(tab)
                if tab == .map && controller.selectedTarget == nil {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeInOut) {
                        toastMessage = "No region open"
                    }
                }
            }
        )
    }

    var body: some View {
        TabView(selection: selectedTab) {
            Tab(
                MainMenuTab.regions.presentation.title,
                systemImage: MainMenuTab.regions.presentation.systemImage,
                value: MainMenuTab.regions
            ) {
                MainMenuNavigationContainer {
                    RegionsScreenView(
                        controller: controller,
                        onRefreshAnnouncements: onRefreshAnnouncements
                    )
                }
            }

            Tab(
                MainMenuTab.library.presentation.title,
                systemImage: MainMenuTab.library.presentation.systemImage,
                value: MainMenuTab.library
            ) {
                MainMenuNavigationContainer {
                    LibraryScreenView(controller: controller)
                }
            }

            Tab(
                MainMenuTab.map.presentation.title,
                systemImage: MainMenuTab.map.presentation.systemImage,
                value: MainMenuTab.map
            ) {
                NavigationStack {
                    if controller.selectedTarget != nil {
                        MapScreenRouteView(
                            controller: controller,
                            sessionHealth: sessionHealth,
                            isMapVisible: controller.selectedMainMenuTab == .map
                        )
                    } else {
                        Color.clear
                    }
                }
                .toolbar(controller.selectedTarget == nil ? .visible : .hidden, for: .tabBar)
            }

            Tab(value: MainMenuTab.community) {
                MainMenuNavigationContainer {
                    if let model = controller.communityScreenModel {
                        CommunityScreenView(
                            model: model,
                            actionDockSide: controller.sceneUIState.actionDockSide
                        )
                    } else {
                        PlaceholderFeatureScreen(
                            title: MainMenuTab.community.presentation.title,
                            systemImage: MainMenuTab.community.presentation.systemImage,
                            message: MainMenuTab.community.presentation.placeholderMessage ?? ""
                        )
                    }
                }
            } label: {
                Label(
                    MainMenuTab.community.presentation.title,
                    systemImage: MainMenuTab.community.presentation.systemImage
                )
            }
            .accessibilityIdentifier(NativeTabTargetReader.communityAccessibilityID)

            Tab(
                MainMenuTab.profile.presentation.title,
                systemImage: MainMenuTab.profile.presentation.systemImage,
                value: MainMenuTab.profile
            ) {
                NavigationStack {
                    Group {
                        if let model = controller.profileScreenModel {
                            ProfileScreenView(
                                model: model,
                                isOffline: controller.hasServerConnectionIssue,
                                onOpenSettings: { isProfileSettingsPresented = true }
                            )
                        } else {
                            PlaceholderFeatureScreen(
                                title: "Profile",
                                systemImage: "person.crop.circle",
                                message: "Profile is unavailable."
                            )
                        }
                    }
                    .navigationDestination(isPresented: $isProfileSettingsPresented) {
                        SettingsScreenView(
                            state: controller.settingsState,
                            showsSubscription: controller.areSubscriptionsEnabled,
                            subscriptionStatus: controller.subscriptionStatus,
                            isPro: controller.hasActiveProEntitlement,
                            onOpenSubscription: controller.presentSubscriptionOptions,
                            onSubmitFeedback: onSubmitFeedback,
                            onActionDockSideChange: controller.setActionDockSide,
                            onActiveColorPresetChange: controller.setActiveColorPreset,
                            onAutomaticActivitySyncChange: controller.setAutomaticActivitySync,
                            onApplyServerBaseURL: controller.applyDebugServerBaseURLOverride,
                            onResetServerBaseURL: controller.resetDebugServerBaseURLOverride,
                            hasOpenRegion: controller.selectedTarget != nil,
                            onClearOpenRegion: { controller.selectTarget(nil) },
                            onResetSavedCameras: controller.resetSavedCameras,
                            onResetTutorials: controller.resetTutorials,
                            onSignOut: onSignOut,
                            onDeleteAccount: {
                                try await controller.deleteAccount()
                                await onSignOut()
                            }
                        )
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toastMessage {
                MapSceneToastView(message: toastMessage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 28)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .task(id: controller.selectedMainMenuTab) {
            guard controller.selectedMainMenuTab == .map, controller.selectedTarget == nil else { return }
            // Let TabView apply the selection before returning to the previous tab.
            await Task.yield()
            guard !Task.isCancelled, controller.selectedMainMenuTab == .map,
                  controller.selectedTarget == nil else { return }
            controller.returnToMainMenuFromMap()
        }
        .task(id: toastMessage) {
            guard let toastMessage else { return }
            try? await Task.sleep(for: .seconds(3))
            guard self.toastMessage == toastMessage else { return }
            withAnimation(.easeInOut) {
                self.toastMessage = nil
            }
        }
        .task(id: canStartTutorials) {
            guard canStartTutorials else { return }
            controller.startMainMenuTutorial()
        }
    }
}

@MainActor
private struct MainMenuNavigationContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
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
