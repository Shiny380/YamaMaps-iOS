import Foundation
import Observation

@MainActor
@Observable
final class MapShellController {
    typealias CachedRegionsLoader = () throws -> [MapRegionProvider]?
    typealias RegionsRefresher = () async throws -> RefreshAvailableRegionsResult
    typealias CachedStylesLoader = () throws -> [MapStyle]
    typealias StylesRefresher = () async throws -> [MapStyle]
    typealias OfflineRegionsLoader = () async -> OfflineRegionBootstrapResult
    typealias OfflineRegionsSnapshotLoader = () async -> [OfflineRegionListItem]
    typealias OfflineRegionsObserver = () -> AsyncStream<[OfflineRegionListItem]>
    typealias OfflineRegionCreator = (_ request: VisibleOfflineRegionCreateRequest) async throws -> [OfflineRegionListItem]
    typealias OfflineRegionRenamer = (_ region: OfflineRegionListItem, _ requestedName: String) async throws -> [OfflineRegionListItem]
    typealias OfflineRegionDeleter = (_ region: OfflineRegionListItem) async throws -> [OfflineRegionListItem]
    typealias ElapsedRealtimeProvider = () -> Int64

    let user: User

    private let mapSessionStore: any MapSessionStoring
    private let loadCachedRegions: CachedRegionsLoader
    private let refreshRegions: RegionsRefresher
    private let loadCachedStyles: CachedStylesLoader
    private let refreshStyles: StylesRefresher
    private let loadOfflineRegions: OfflineRegionsLoader
    private let currentOfflineRegions: OfflineRegionsSnapshotLoader
    private let observeOfflineRegions: OfflineRegionsObserver
    private let createOfflineRegion: OfflineRegionCreator
    private let renameOfflineRegion: OfflineRegionRenamer
    private let deleteOfflineRegion: OfflineRegionDeleter
    private let connectionMonitor: ServerConnectionMonitor?
    private let runtimeServerEnvironment: RuntimeServerEnvironment
    private let canvasRepository: CanvasRepository
    private let mapUIPreferencesStore: MapUIPreferencesStore
    private let introSeenStore: IntroSeenStore
    private let nowElapsedRealtimeMilliseconds: ElapsedRealtimeProvider

    private(set) var regionProviders: [MapRegionProvider] = []
    private(set) var baseMapStyles: [MapStyle] = []
    private(set) var offlineRegions: [OfflineRegionListItem] = []
    private(set) var regionHistoryNames: [String] = []
    private(set) var activeShellRoute: AppShellRoute = .mainMenu
    private(set) var selectedMainMenuTab: MainMenuTab = .regions
    private(set) var mapReturnTab: MainMenuTab = .regions
    private(set) var selectedRegionsTab: RegionsTab = .online
    private(set) var selectedTarget: SelectedMapTarget?
    private(set) var regionNavigationNonce: Int = 0
    private(set) var hasServerConnectionIssue = false
    private(set) var isLoadingInitial = false
    private(set) var isRefreshing = false
    private(set) var errorMessage: String?
    private(set) var onlineRegionOpenEffect: OnlineRegionOpenEffectState?
    private(set) var offlineRegionOpenEffect: OfflineRegionOpenEffectState?
    private(set) var routeDisplay = MapRouteDisplayState()
    private(set) var sceneUIState = MapSceneUIState()
    let drawingCanvasSession = DrawingCanvasSessionState()
    private(set) var settingsState: SettingsScreenState
    private(set) var pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?
    private(set) var pendingLibraryCanvasNavigation: PendingLibraryCanvasNavigation?
    private(set) var pendingExternalOpenRequest: PendingExternalMapOpenRequest?
    private(set) var pendingExternalFileOpenState = PendingExternalFileOpenState()
    private(set) var confirmedExternalFileOpenRequest: ExternalFileOpenRequest?
    private(set) var resolvedOpenAction: ResolvedMapSceneOpenAction?
    private(set) var savedCanvases: [SavedCanvas] = []
    private(set) var pendingCanvasCloseAction: PendingCanvasCloseAction?
    private(set) var showsLibraryCanvasCloseDialog = false
    private(set) var showsLibraryCanvasSaveDialog = false
    private(set) var libraryCanvasSaveName = ""
    private(set) var pendingDiscardedCanvasRegionID: String?
    private(set) var skipDraftRestoreForNextRegionLoad = false
    private(set) var onlineStyleBucket = StyleStateBucket()
    private(set) var offlineStyleBucket = StyleStateBucket()
    private(set) var showsIntroductionDialog = false
    private(set) var isCompletingIntroduction = false
    private(set) var externalFileOpenNotice: String?
    private(set) var libraryNotice: String?

    private var lastMapOpenKey: MapOpenKey?
    private var lastViewedCamera: SavedMapCamera?
    private var savedCamerasByMapKey: [String: SavedMapCamera]
    private var savedLayerOverridesByKey: [String: [String: LayerGroupOverride]]
    private var savedAllowLayeringByKey: [String: Bool]
    private var preferredOnlineStyleIDsByRegion: [String: String]
    private var hasLoadedInitialData = false
    private var nextLibraryRequestToken = 1
    private var lastExternalFileOpenFingerprint: String?
    private var lastExternalFileOpenAtMilliseconds: Int64 = 0
    private var nextExternalFileOpenRequestID: Int64 = 0
    private var offlineRegionObservationTask: Task<Void, Never>?

    init(
        user: User,
        mapSessionStore: any MapSessionStoring,
        connectionMonitor: ServerConnectionMonitor? = nil,
        runtimeServerEnvironment: RuntimeServerEnvironment = .shared,
        mapUIPreferencesStore: MapUIPreferencesStore = MapUIPreferencesStore(),
        introSeenStore: IntroSeenStore = IntroSeenStore(),
        canvasRepository: CanvasRepository = CanvasRepository(),
        loadCachedRegions: @escaping CachedRegionsLoader,
        refreshRegions: @escaping RegionsRefresher,
        loadCachedStyles: @escaping CachedStylesLoader,
        refreshStyles: @escaping StylesRefresher,
        loadOfflineRegions: @escaping OfflineRegionsLoader = { OfflineRegionBootstrapResult() },
        currentOfflineRegions: @escaping OfflineRegionsSnapshotLoader = { [] },
        observeOfflineRegions: @escaping OfflineRegionsObserver = { AsyncStream { $0.finish() } },
        createOfflineRegion: @escaping OfflineRegionCreator = { _ in [] },
        renameOfflineRegion: @escaping OfflineRegionRenamer = { _, _ in [] },
        deleteOfflineRegion: @escaping OfflineRegionDeleter = { _ in [] },
        nowElapsedRealtimeMilliseconds: @escaping ElapsedRealtimeProvider = {
            Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        }
    ) {
        self.user = user
        self.mapSessionStore = mapSessionStore
        self.connectionMonitor = connectionMonitor
        self.runtimeServerEnvironment = runtimeServerEnvironment
        self.canvasRepository = canvasRepository
        self.mapUIPreferencesStore = mapUIPreferencesStore
        self.introSeenStore = introSeenStore
        self.loadCachedRegions = loadCachedRegions
        self.refreshRegions = refreshRegions
        self.loadCachedStyles = loadCachedStyles
        self.refreshStyles = refreshStyles
        self.loadOfflineRegions = loadOfflineRegions
        self.currentOfflineRegions = currentOfflineRegions
        self.observeOfflineRegions = observeOfflineRegions
        self.createOfflineRegion = createOfflineRegion
        self.renameOfflineRegion = renameOfflineRegion
        self.deleteOfflineRegion = deleteOfflineRegion
        self.nowElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds

        let restoredSnapshot = (try? mapSessionStore.loadSnapshot()) ?? nil
        self.selectedTarget = restoredSnapshot?.selectedTarget
        self.selectedMainMenuTab = restoredSnapshot?.selectedMainMenuTab ?? .regions
        self.mapReturnTab = restoredSnapshot?.mapReturnTab ?? .regions
        self.selectedRegionsTab = restoredSnapshot?.selectedRegionsTab ?? .online
        self.lastMapOpenKey = restoredSnapshot?.lastMapOpenKey.flatMap(MapOpenKey.init(rawValue:))
        self.lastViewedCamera = restoredSnapshot?.lastViewedCamera
        self.savedCamerasByMapKey = restoredSnapshot?.savedCamerasByMapKey ?? [:]
        self.savedLayerOverridesByKey = restoredSnapshot?.savedLayerOverridesByKey ?? [:]
        self.savedAllowLayeringByKey = restoredSnapshot?.savedAllowLayeringByKey ?? [:]
        self.preferredOnlineStyleIDsByRegion = restoredSnapshot?.preferredOnlineStyleIDsByRegion ?? [:]

        let initialActionDockSide = mapUIPreferencesStore.storedActionDockSide() ?? restoredSnapshot?.actionDockSide ?? .bottomRight
        let initialActiveColorPreset = mapUIPreferencesStore.storedActiveColorPreset() ?? .teal
        let initialServerBaseURL = (try? runtimeServerEnvironment.currentServerBaseURLString()) ?? ""
        self.settingsState = SettingsScreenState(
            userID: user.id,
            userEmail: user.email,
            actionDockSide: initialActionDockSide,
            activeColorPreset: initialActiveColorPreset,
            currentServerBaseURL: initialServerBaseURL,
            showsDebugServerOverride: runtimeServerEnvironment.isRuntimeOverrideEnabled
        )
        self.sceneUIState = MapSceneUIState(actionDockSide: initialActionDockSide)
        self.showsIntroductionDialog = !introSeenStore.hasSeenIntro(userID: user.id)
        refreshSavedCanvasesForSelectedRegion()
        startOfflineRegionObservation()
    }

    convenience init(
        user: User,
        unauthorizedNotifier: UnauthorizedNotifier,
        mapSessionStore: (any MapSessionStoring)? = nil
    ) {
        let resolvedMapSessionStore = mapSessionStore ?? MapSessionStore()
        let runtimeServerEnvironment = RuntimeServerEnvironment.shared
        let serverBaseURL = (try? runtimeServerEnvironment.currentServerBaseURLString()) ?? ""
        let connectionMonitor = ServerConnectionMonitor(serverBaseURL: serverBaseURL)
        let authRepository = SupabaseAuthRepository(
            unauthorizedNotifier: unauthorizedNotifier
        )
        let client = SharedAuthenticatedHTTPClient(
            authRepository: authRepository,
            connectionMonitor: connectionMonitor
        )
        MapLibreResourceNetworking.install(
            authRepository: authRepository,
            connectionMonitor: connectionMonitor
        )
        let availableRegionsRepository = AvailableRegionsRepository(client: client)
        let baseMapStylesRepository = BaseMapStylesRepository(client: client)
        let offlineRegionsRepository = OfflineRegionsRepository(
            manager: MapLibreNativeOfflinePackManager()
        )

        self.init(
            user: user,
            mapSessionStore: resolvedMapSessionStore,
            connectionMonitor: connectionMonitor,
            runtimeServerEnvironment: runtimeServerEnvironment,
            loadCachedRegions: {
                try availableRegionsRepository.loadCachedRegions()
            },
            refreshRegions: {
                try await availableRegionsRepository.refreshRegions()
            },
            loadCachedStyles: {
                try baseMapStylesRepository.loadCachedStyles()
            },
            refreshStyles: {
                try await baseMapStylesRepository.refreshStyles()
            },
            loadOfflineRegions: {
                await offlineRegionsRepository.initializeIfNeeded()
                return await offlineRegionsRepository.currentBootstrapResult()
            },
            currentOfflineRegions: {
                await offlineRegionsRepository.initializeIfNeeded()
                return offlineRegionsRepository.offlineRegions
            },
            observeOfflineRegions: {
                offlineRegionsRepository.offlineRegionUpdates()
            },
            createOfflineRegion: { request in
                await offlineRegionsRepository.initializeIfNeeded()
                _ = try await offlineRegionsRepository.createVisibleRegion(request: request)
                return offlineRegionsRepository.offlineRegions
            },
            renameOfflineRegion: { region, requestedName in
                await offlineRegionsRepository.initializeIfNeeded()
                try await offlineRegionsRepository.renameRegion(region, requestedName: requestedName)
                return offlineRegionsRepository.offlineRegions
            },
            deleteOfflineRegion: { region in
                await offlineRegionsRepository.initializeIfNeeded()
                try await offlineRegionsRepository.deleteRegion(region)
                return offlineRegionsRepository.offlineRegions
            }
        )
    }

    var sceneInput: MapSceneInput {
        MapSceneInput(
            selectedTarget: selectedTarget,
            regionNavigationNonce: regionNavigationNonce,
            baseMapStyles: baseMapStyles,
            hasServerConnectionIssue: hasServerConnectionIssue,
            onlineRegionOpenEffect: onlineRegionOpenEffect,
            offlineRegionOpenEffect: offlineRegionOpenEffect,
            routeDisplay: routeDisplay,
            pendingLibraryOpenRequest: pendingLibraryOpenRequest,
            pendingExternalOpenRequest: pendingExternalOpenRequest,
            resolvedOpenAction: resolvedOpenAction,
            initialCamera: resolveInitialMapSceneCamera(
                currentMapOpenKey: MapOpenKey(target: selectedTarget),
                lastViewedCamera: lastViewedCamera,
                savedCamerasByMapKey: savedCamerasByMapKey
            ),
            tileSources: currentTileSources,
            layerGroups: currentLayerGroups,
            orderedLayerGroups: activeStyleBucket.orderedLayerGroups,
            uiState: sceneUIState,
            locationState: MapLocationState(),
            bearingBoxState: MapBearingBoxState(),
            isActionDockExpanded: false,
            currentCanvasName: sceneUIState.activityState == .draw ? drawingCanvasSession.currentCanvasName : nil,
            lineTrackingDisplay: nil,
            isLineTrackingActive: false,
            isRecordingStarted: false,
            isRecordingPaused: false,
            isFreehandActive: false
        )
    }

    var rootNavRegion: NavRegion? {
        AvailableRegionsTree(providers: regionProviders).root
    }

    var regionHistory: [NavRegion] {
        guard let rootNavRegion else {
            return []
        }
        return resolveRegionHistory(root: rootNavRegion, historyNames: regionHistoryNames)
    }

    var currentRegion: NavRegion? {
        guard let rootNavRegion else {
            return nil
        }
        return resolveCurrentBrowsableRegion(root: rootNavRegion, historyNames: regionHistoryNames)
    }

    var currentAllowLayering: Bool {
        allowLayering(for: currentLayerOverrideKey)
    }

    var currentTileSources: [String: TileSource] {
        activeStyleBucket.tileSettings
    }

    var currentLayerGroups: [String: LayerGroup] {
        activeStyleBucket.layerGroups
    }

    var availableOnlineRegions: [NavRegion] {
        AvailableRegionsTree(providers: regionProviders).availableLeafRegions
    }

    var selectedOnlineRegion: NavRegion? {
        guard case let .online(target) = selectedTarget else {
            return nil
        }
        return availableOnlineRegions.first { $0.id == target.regionID }
    }

    func loadServerDataIfNeeded() async {
        guard !hasLoadedInitialData else {
            return
        }
        hasLoadedInitialData = true
        await refreshServerData(force: false)
    }

    func reloadServerData() async {
        await refreshServerData(force: true)
    }

    func showMainMenu() {
        activeShellRoute = .mainMenu
    }

    func returnToMainMenuFromMap() {
        selectMainMenuTab(mapReturnTab)
        showMainMenu()
    }

    func showMapScreen() {
        activeShellRoute = .map
    }

    func openOnlineRegionFromRegions(_ region: NavRegion) {
        guard let target = SelectedOnlineMapTarget(regionID: region.id) else {
            return
        }
        setMapReturnTab(selectedMainMenuTab)
        selectTarget(.online(target))
        showMapScreen()
    }

    func openOfflineRegionFromRegions(_ region: OfflineRegionListItem) {
        guard let target = region.selectedTarget else {
            return
        }
        setMapReturnTab(selectedMainMenuTab)
        selectTarget(.offline(target))
        showMapScreen()
    }

    func refreshOfflineRegions() async {
        offlineRegions = await currentOfflineRegions()
    }

    private func startOfflineRegionObservation() {
        offlineRegionObservationTask?.cancel()
        offlineRegionObservationTask = Task { [weak self] in
            guard let self else {
                return
            }
            for await regions in observeOfflineRegions() {
                self.offlineRegions = regions
            }
        }
    }

    func createOfflineRegionFromMap(
        selection: OfflineRegionSelection,
        defaultRegionMinimumZoom: Double,
        selectedSourceIDs: [String]
    ) async {
        guard let request = resolveVisibleOfflineRegionCreateRequest(
            selection: selection,
            defaultRegionMinimumZoom: defaultRegionMinimumZoom,
            selectedSourceIDs: selectedSourceIDs
        ) else {
            errorMessage = Self.offlineRegionCreateFailureMessage
            return
        }

        do {
            offlineRegions = try await createOfflineRegion(request)
        } catch {
            errorMessage = Self.offlineRegionCreateFailureMessage
        }
    }

    private static let offlineRegionCreateFailureMessage = "Failed to create offline region"

    private func resolveVisibleOfflineRegionCreateRequest(
        selection: OfflineRegionSelection,
        defaultRegionMinimumZoom: Double,
        selectedSourceIDs: [String]
    ) -> VisibleOfflineRegionCreateRequest? {
        guard let selectedOnlineRegion,
              let sourceRegionBounds = selectedOnlineRegion.bounds,
              let resolvedStyleID = resolveOfflineCreateStyleID() else {
            return nil
        }

        guard let onlineStyleURI = resolveOfflineCreateOnlineStyleURI(styleID: resolvedStyleID) else {
            return nil
        }

        return VisibleOfflineRegionCreateRequest(
            selection: selection,
            sourceRegionID: selectedOnlineRegion.id,
            sourceRegionName: selectedOnlineRegion.name,
            styleID: resolvedStyleID,
            onlineStyleURI: onlineStyleURI,
            sourceRegionBounds: sourceRegionBounds,
            defaultRegionMinimumZoom: defaultRegionMinimumZoom,
            selectedSourceIDs: selectedSourceIDs
        )
    }

    private func resolveOfflineCreateStyleID() -> String? {
        let endpoints = ServerEndpointBuilder(environmentProvider: runtimeServerEnvironment)
        return onlineStyleBucket.selectedStyleID
            ?? onlineRegionOpenEffect?.styleSelection?.styleID
            ?? endpoints.styleID(from: onlineStyleBucket.loadedStyleURI.flatMap(URL.init(string:)))
            ?? endpoints.styleID(from: onlineStyleBucket.requestedStyleURI.flatMap(URL.init(string:)))
    }

    private func resolveOfflineCreateOnlineStyleURI(styleID: String) -> String? {
        let endpoints = ServerEndpointBuilder(environmentProvider: runtimeServerEnvironment)
        return onlineRegionOpenEffect?.styleSelection?.styleURI
            ?? (try? endpoints.styleURL(id: styleID).absoluteString)
            ?? onlineStyleBucket.loadedStyleURI
            ?? onlineStyleBucket.requestedStyleURI
    }

    func renameOfflineRegionFromRegions(_ region: OfflineRegionListItem, requestedName: String) async -> Bool {
        do {
            offlineRegions = try await renameOfflineRegion(region, requestedName)
            return true
        } catch {
            errorMessage = "Failed to rename offline region"
            return false
        }
    }

    func deleteOfflineRegionFromRegions(_ region: OfflineRegionListItem) async {
        do {
            offlineRegions = try await deleteOfflineRegion(region)
            if case let .offline(target) = selectedTarget, target.offlineRegionID == region.id {
                selectTarget(nil)
            }
        } catch {
            errorMessage = "Failed to delete offline region"
        }
    }

    func handleRegionsOnlineRegionTap(_ region: NavRegion) {
        switch handleOnlineRegionTap(region) {
        case .ignored, .navigated:
            break
        case .openLeafRegion:
            openOnlineRegionFromRegions(region)
        }
    }

    func handleRegionsRootProviderRegionTap(providerID: String, region: NavRegion) {
        switch handleRootProviderRegionTap(providerID: providerID, region: region) {
        case .ignored, .navigated:
            break
        case .openLeafRegion:
            openOnlineRegionFromRegions(region)
        }
    }

    func showRootRegions() {
        guard let rootNavRegion else {
            return
        }
        regionHistoryNames = [rootNavRegion.name]
    }

    func showProviderRegions(_ providerID: String) {
        guard let rootNavRegion,
              let providerRegion = rootNavRegion.subRegions.first(where: { $0.id == providerRegionID(providerID) }) else {
            return
        }
        regionHistoryNames = collapseProviderOnlyHistory(
            rootName: rootNavRegion.name,
            resolvedHistory: [rootNavRegion, providerRegion]
        )
    }

    func handleOnlineRegionTap(_ region: NavRegion) -> OnlineRegionBrowseResult {
        switch resolveOnlineRegionClickAction(region) {
        case .ignore:
            return .ignored
        case .navigateToSubRegion:
            regionHistoryNames = regionHistoryNames + [region.name]
            return .navigated
        case .openLeafRegion:
            return .openLeafRegion
        }
    }

    func handleRootProviderRegionTap(providerID: String, region: NavRegion) -> OnlineRegionBrowseResult {
        guard let rootNavRegion,
              let providerRegion = rootNavRegion.subRegions.first(where: { $0.id == providerRegionID(providerID) }) else {
            return .ignored
        }

        switch resolveOnlineRegionClickAction(region) {
        case .ignore:
            return .ignored
        case .navigateToSubRegion:
            regionHistoryNames = [rootNavRegion.name, providerRegion.name, region.name]
            return .navigated
        case .openLeafRegion:
            return .openLeafRegion
        }
    }

    func navigateBackFromCurrentRegion() {
        guard let rootNavRegion,
              regionHistoryNames.count > 1 else {
            return
        }

        let updated = collapseProviderOnlyHistory(
            rootName: rootNavRegion.name,
            resolvedHistory: resolveRegionHistory(
                root: rootNavRegion,
                historyNames: Array(regionHistoryNames.dropLast())
            )
        )
        regionHistoryNames = updated
    }

    func selectTarget(_ target: SelectedMapTarget?) {
        let didChangeTarget = selectedTarget != target
        selectedTarget = target
        if didChangeTarget {
            regionNavigationNonce += 1
            coordinateDrawingSessionForRegionOpen(target: target)
            syncCanvasSessionForSelectedRegionChange()
        } else {
            refreshSavedCanvasesForSelectedRegion()
        }
        runSceneOpenEffects()
        persistSessionSnapshot()
    }

    func selectMainMenuTab(_ tab: MainMenuTab) {
        guard selectedMainMenuTab != tab else {
            return
        }
        selectedMainMenuTab = tab
        persistSessionSnapshot()
    }

    func setMapReturnTab(_ tab: MainMenuTab) {
        guard mapReturnTab != tab else {
            return
        }
        mapReturnTab = tab
        persistSessionSnapshot()
    }

    func selectRegionsTab(_ tab: RegionsTab) {
        guard selectedRegionsTab != tab else {
            return
        }
        selectedRegionsTab = tab
        persistSessionSnapshot()
    }

    func getSavedCamera(for mapOpenKey: MapOpenKey?) -> SavedMapCamera? {
        guard let mapOpenKey else {
            return nil
        }
        return savedCamerasByMapKey[mapOpenKey.rawValue]
    }

    func updateCamera(_ camera: SavedMapCamera, for mapOpenKey: MapOpenKey) {
        lastViewedCamera = camera
        savedCamerasByMapKey[mapOpenKey.rawValue] = camera
        lastMapOpenKey = mapOpenKey
        persistSessionSnapshot()
    }

    func setLastMapOpenKey(_ mapOpenKey: MapOpenKey?) {
        lastMapOpenKey = mapOpenKey
        persistSessionSnapshot()
    }

    func preferredOnlineStyleID(forRegion regionID: String?) -> String? {
        guard let regionID else {
            return nil
        }
        return preferredOnlineStyleIDsByRegion[regionID]
    }

    func setPreferredOnlineStyleID(_ styleID: String?, forRegion regionID: String?) {
        guard let regionID, let styleID else {
            return
        }
        preferredOnlineStyleIDsByRegion[regionID] = styleID
        persistSessionSnapshot()
    }

    func layerOverrides(for key: String?) -> [String: LayerGroupOverride] {
        guard let key else {
            return [:]
        }
        return savedLayerOverridesByKey[key] ?? [:]
    }

    func allowLayering(for key: String?) -> Bool {
        guard let key else {
            return false
        }
        return savedAllowLayeringByKey[key] ?? false
    }

    func updateLayerGroupOverride(
        layerOverrideKey: String,
        groupID: String,
        visible: Bool? = nil,
        opacity: Double? = nil
    ) {
        let existingOverrides = savedLayerOverridesByKey[layerOverrideKey] ?? [:]
        let currentOverride = existingOverrides[groupID] ?? LayerGroupOverride()
        let updatedOverride = LayerGroupOverride(
            visible: visible ?? currentOverride.visible,
            opacity: opacity ?? currentOverride.opacity
        )
        savedLayerOverridesByKey[layerOverrideKey] = existingOverrides.merging([groupID: updatedOverride]) { _, new in new }
        persistSessionSnapshot()
    }

    func updateAllowLayering(
        layerOverrideKey: String,
        allowLayering: Bool
    ) {
        savedAllowLayeringByKey[layerOverrideKey] = allowLayering
        persistSessionSnapshot()
    }

    func updateActiveLayerVisibility(groupID: String, isVisible: Bool) {
        guard let layerOverrideKey = currentLayerOverrideKey else {
            return
        }

        let currentGroups = activeStyleBucket.layerGroups
        guard let targetGroup = currentGroups[groupID] else {
            return
        }

        if targetGroup.avoidOverlap && !allowLayering(for: layerOverrideKey) && isVisible {
            let update = selectExclusiveLayerGroup(
                currentGroups: currentGroups,
                selectedGroupID: groupID
            )
            replaceActiveLayerGroups(update.groups)
            persistOverrides(for: layerOverrideKey, groups: update.groups, groupIDs: update.changedGroupIDs)
            return
        }

        let updatedGroups = updateLayerGroups(currentGroups: currentGroups, groupID: groupID) { group in
            group.updatingVisibility(isVisible)
        }
        replaceActiveLayerGroups(updatedGroups)
        persistOverrides(for: layerOverrideKey, groups: updatedGroups, groupIDs: Set([groupID]))
    }

    func updateActiveLayerOpacity(groupID: String, opacity: Double) {
        guard let layerOverrideKey = currentLayerOverrideKey else {
            return
        }

        let clampedOpacity = min(max(opacity, 0), 1)
        let updatedGroups = updateLayerGroups(currentGroups: activeStyleBucket.layerGroups, groupID: groupID) { group in
            group.updatingOpacity(clampedOpacity)
        }
        replaceActiveLayerGroups(updatedGroups)
        persistOverrides(for: layerOverrideKey, groups: updatedGroups, groupIDs: Set([groupID]))
    }

    func updateActiveAllowLayering(_ allowLayering: Bool) {
        guard let layerOverrideKey = currentLayerOverrideKey else {
            return
        }

        updateAllowLayering(layerOverrideKey: layerOverrideKey, allowLayering: allowLayering)
        guard allowLayering == false else {
            return
        }

        let normalized = normalizeExclusiveLayerGroups(
            currentGroups: activeStyleBucket.layerGroups,
            orderedGroupIDs: activeStyleBucket.layerGroupOrder
        )
        replaceActiveLayerGroups(normalized.groups)
        persistOverrides(for: layerOverrideKey, groups: normalized.groups, groupIDs: normalized.changedGroupIDs)
    }

    func queuePendingRouteDisplay(_ request: PendingRouteDisplayRequest) {
        routeDisplay = MapRouteDisplayState(
            displayedRoute: routeDisplay.displayedRoute,
            pendingRequest: request
        )
        consumePendingRouteDisplayIfPossible()
    }

    func changeActivityState(to activityState: MapActivityState) {
        handleDrawingActivityCleanup(
            activityState: activityState,
            cacheCurrentDraft: { [weak self] in
                guard let self else { return }
                cacheCurrentDraft(
                    drawingCanvasSession: self.drawingCanvasSession,
                    regionID: self.activeCanvasRegionID
                )
            },
            drawingCanvasState: drawingCanvasSession.canvasState,
            closeLayersSheet: { [weak self] in
                guard let self, sceneUIState.activeSheet == .layers else {
                    return
                }
                sceneUIState = sceneUIState.clearingPresentation()
            }
        )
        sceneUIState = sceneUIState.changingActivity(to: activityState)
    }

    var activeCanvasRegionID: String? {
        selectedTarget?.canonicalRegionID
    }

    func refreshSavedCanvasesForSelectedRegion() {
        refreshSavedCanvases(for: activeCanvasRegionID)
    }

    @discardableResult
    func saveActiveCanvas(name: String, notes: String? = nil, overwriteCanvasID: String? = nil) throws -> SavedCanvas? {
        guard let regionID = activeCanvasRegionID else {
            return nil
        }

        let requestedNotes = notes ?? drawingCanvasSession.currentCanvasNotes
        let savedCanvas = try canvasRepository.saveCanvas(
            userID: user.id,
            regionID: regionID,
            canvasID: overwriteCanvasID,
            name: name,
            notes: requestedNotes,
            drawings: drawingCanvasSession.canvasState.snapshotDrawings()
        )
        drawingCanvasSession.currentCanvasSourceID = savedCanvas.id
        drawingCanvasSession.currentCanvasInfo = savedCanvas.info
        drawingCanvasSession.setDraft(
            drawingCanvasSession.snapshotCurrentDraft(
                sourceCanvasID: savedCanvas.id,
                name: savedCanvas.name,
                notes: savedCanvas.notes
            ),
            forRegionID: regionID
        )
        refreshSavedCanvasesForSelectedRegion()
        syncSavedCanvasToDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: regionID,
            regionID: regionID,
            savedCanvas: savedCanvas
        )
        return savedCanvas
    }

    func deleteSavedCanvas(_ savedCanvas: SavedCanvas) throws {
        try canvasRepository.deleteCanvas(userID: user.id, regionID: savedCanvas.regionID, canvasID: savedCanvas.id)
        detachDeletedCanvasFromDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            regionID: savedCanvas.regionID,
            deletedCanvasID: savedCanvas.id
        )
        refreshSavedCanvasesForSelectedRegion()
    }

    func beginDrawingForSelectedRegion() {
        beginDrawingForActiveRegion(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            clearTrackedLine: { [weak self] in self?.clearDisplayedRoutePreservingPendingRequest() },
            setDrawingCanvasVisible: { [weak self] in self?.setDrawingCanvasVisible($0) },
            setActivityState: { [weak self] in self?.changeActivityState(to: $0) }
        )
        drawingCanvasSession.loadedCanvasRegionID = activeCanvasRegionID
    }

    func requestCloseDrawingIfDirty(continueClose: @escaping @Sendable () -> Void) {
        requestCanvasCloseIfDirty(
            drawingCanvasSession: drawingCanvasSession,
            savedCanvases: savedCanvases,
            setPendingCanvasCloseAction: { [weak self] in self?.pendingCanvasCloseAction = $0 },
            setShowUnsavedCanvasChangesDialog: { [weak self] show in
                guard let self else { return }
                self.sceneUIState = show
                    ? self.sceneUIState.presenting(dialog: .unsavedCanvasChanges)
                    : self.sceneUIState.clearingPresentation()
            },
            continueClose: continueClose
        )
    }

    func confirmPendingCanvasClose() {
        continuePendingCanvasClose(
            pendingCanvasCloseAction: pendingCanvasCloseAction,
            setPendingCanvasCloseAction: { [weak self] in self?.pendingCanvasCloseAction = $0 },
            setShowUnsavedCanvasChangesDialog: { [weak self] show in
                guard let self else { return }
                self.sceneUIState = show
                    ? self.sceneUIState.presenting(dialog: .unsavedCanvasChanges)
                    : self.sceneUIState.clearingPresentation()
            }
        )
    }

    func dismissPendingCanvasClose() {
        cancelPendingCanvasClose(
            setPendingCanvasCloseAction: { [weak self] in self?.pendingCanvasCloseAction = $0 },
            setShowUnsavedCanvasChangesDialog: { [weak self] show in
                guard let self else { return }
                self.sceneUIState = show
                    ? self.sceneUIState.presenting(dialog: .unsavedCanvasChanges)
                    : self.sceneUIState.clearingPresentation()
            }
        )
    }

    func hidePendingCanvasCloseDialog() {
        guard sceneUIState.activeDialog == .unsavedCanvasChanges else {
            return
        }
        sceneUIState = sceneUIState.clearingPresentation()
    }

    func loadSavedCanvasIntoActiveSession(_ savedCanvas: SavedCanvas) {
        guard let regionID = activeCanvasRegionID else {
            return
        }

        loadSavedCanvasIntoSession(
            regionID: regionID,
            savedCanvas: savedCanvas,
            drawingCanvasSession: drawingCanvasSession
        )
        drawingCanvasSession.loadedCanvasRegionID = regionID
    }

    func applyDraftCanvasInfo(title: String, notes: String) {
        applyDraftCanvasInfoToSession(
            drawingCanvasSession: drawingCanvasSession,
            regionID: activeCanvasRegionID,
            sourceCanvasID: drawingCanvasSession.currentCanvasSourceID,
            title: title,
            notes: notes
        )
    }

    func updateSavedCanvasInfo(_ savedCanvas: SavedCanvas, title: String, notes: String) throws -> SavedCanvas {
        let updatedCanvas = try canvasRepository.saveCanvas(
            userID: user.id,
            regionID: savedCanvas.regionID,
            canvasID: savedCanvas.id,
            name: title,
            notes: notes,
            drawings: savedCanvas.drawings
        )
        syncSavedCanvasToDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            regionID: savedCanvas.regionID,
            savedCanvas: updatedCanvas
        )
        refreshSavedCanvasesForSelectedRegion()
        return updatedCanvas
    }

    func importGeoJSONCanvas(_ importedCanvas: ImportedCanvasPayload) throws -> SavedCanvas {
        let savedCanvas = try canvasRepository.saveCanvas(
            userID: user.id,
            regionID: importedCanvas.regionID,
            canvasID: nil,
            name: importedCanvas.canvasName,
            notes: importedCanvas.canvasNotes,
            drawings: importedCanvas.drawings
        )
        if importedCanvas.regionID == activeCanvasRegionID {
            refreshSavedCanvasesForSelectedRegion()
        }
        return savedCanvas
    }

    func presentSheet(_ sheet: MapSceneSheet?) {
        if let sheet {
            sceneUIState = sceneUIState.presenting(sheet: sheet)
        } else {
            sceneUIState = sceneUIState.clearingPresentation()
        }
    }

    func presentDialog(_ dialog: MapSceneDialog?) {
        if let dialog {
            sceneUIState = sceneUIState.presenting(dialog: dialog)
        } else {
            sceneUIState = sceneUIState.clearingPresentation()
        }
    }

    func selectBaseMapStyle(_ mapStyle: MapStyle) {
        guard let regionID = selectedOnlineRegion?.id else {
            return
        }

        setPreferredOnlineStyleID(mapStyle.id, forRegion: regionID)
        runSceneOpenEffects()
    }

    func handleActiveStyleLoaded(
        styleURI: String?,
        styleJSON: String?
    ) {
        switch selectedTarget {
        case .online:
            if let updatedBucket = applyStyleLoadedCallback(
                currentBucket: onlineStyleBucket,
                loadedStyleURI: styleURI,
                loadedStyleJSON: styleJSON,
                resolvedStyleID: styleURI.map {
                    resolveLoadedStyleID(
                        loadedStyleURI: $0,
                        activeMode: .online,
                        selectedStyleID: onlineStyleBucket.selectedStyleID
                    )
                } ?? onlineStyleBucket.selectedStyleID,
                layerOverrides: layerOverrides(for: currentLayerOverrideKey)
            ) {
                onlineStyleBucket = updatedBucket
            }
        case .offline:
            if let updatedBucket = applyStyleLoadedCallback(
                currentBucket: offlineStyleBucket,
                loadedStyleURI: styleURI,
                loadedStyleJSON: styleJSON,
                resolvedStyleID: styleURI.map {
                    resolveLoadedStyleID(
                        loadedStyleURI: $0,
                        activeMode: .offline,
                        selectedStyleID: offlineStyleBucket.selectedStyleID
                    )
                } ?? offlineStyleBucket.selectedStyleID,
                layerOverrides: layerOverrides(for: currentLayerOverrideKey)
            ) {
                offlineStyleBucket = updatedBucket
            }
        case nil:
            break
        }
    }

    func setActionDockSide(_ actionDockSide: MapActionDockSide) {
        guard sceneUIState.actionDockSide != actionDockSide else {
            return
        }
        sceneUIState = sceneUIState.settingActionDockSide(actionDockSide)
        settingsState = settingsState.settingActionDockSide(actionDockSide)
        mapUIPreferencesStore.saveActionDockSide(actionDockSide)
        persistSessionSnapshot()
    }

    func setActiveColorPreset(_ activeColorPreset: ActiveColorPreset) {
        guard settingsState.activeColorPreset != activeColorPreset else {
            return
        }
        settingsState = settingsState.settingActiveColorPreset(activeColorPreset)
        mapUIPreferencesStore.saveActiveColorPreset(activeColorPreset)
    }

    func isValidDebugServerBaseURL(_ serverURL: String) -> Bool {
        runtimeServerEnvironment.isValidServerBaseURL(serverURL)
    }

    func applyDebugServerBaseURLOverride(_ serverURL: String) throws {
        try runtimeServerEnvironment.applyDebugOverride(serverURL)
        let currentServerBaseURL = try runtimeServerEnvironment.currentServerBaseURLString()
        settingsState = settingsState.settingCurrentServerBaseURL(currentServerBaseURL)
        connectionMonitor?.updateTrackedServerBaseURL(currentServerBaseURL)
    }

    func resetDebugServerBaseURLOverride() {
        runtimeServerEnvironment.resetDebugOverride()
        let currentServerBaseURL = (try? runtimeServerEnvironment.currentServerBaseURLString()) ?? ""
        settingsState = settingsState.settingCurrentServerBaseURL(currentServerBaseURL)
        connectionMonitor?.updateTrackedServerBaseURL(currentServerBaseURL)
    }

    func completeIntroduction() {
        guard showsIntroductionDialog, !isCompletingIntroduction else {
            return
        }
        isCompletingIntroduction = true
        introSeenStore.markIntroSeen(userID: user.id)
        showsIntroductionDialog = false
        isCompletingIntroduction = false
    }

    func resetIntroduction() {
        introSeenStore.resetIntroSeen(userID: user.id)
        showsIntroductionDialog = true
        isCompletingIntroduction = false
    }

    func setDrawingCanvasVisible(_ isVisible: Bool) {
        sceneUIState = sceneUIState.settingDrawingCanvasVisible(isVisible)
    }

    func setDisplayedRouteVisible(_ isVisible: Bool) {
        sceneUIState = sceneUIState.settingDisplayedRouteVisible(isVisible)
    }

    func showRoute(_ payload: RouteDisplayPayload) {
        routeDisplay = MapRouteDisplayState(displayedRoute: payload)
    }

    func clearDisplayedRoute() {
        routeDisplay = MapRouteDisplayState()
    }

    private func clearDisplayedRoutePreservingPendingRequest() {
        routeDisplay = MapRouteDisplayState(pendingRequest: routeDisplay.pendingRequest)
    }

    func queueLibraryMapOpenRequest(_ request: PendingLibraryMapOpenRequest) {
        pendingLibraryOpenRequest = request
        resolveMapSceneOpenRequestsIfPossible()
    }

    func requestLibraryCanvasOpen(_ savedCanvas: SavedCanvas) {
        libraryNotice = nil

        let currentRegionID = drawingCanvasSession.loadedCanvasRegionID
        let currentSavedCanvases = currentRegionID.flatMap { try? canvasRepository.loadCanvases(userID: user.id, regionID: $0) } ?? []
        let requestToken = nextLibraryRequestToken
        nextLibraryRequestToken += 1

        switch resolveLibraryCanvasOpenDecision(
            savedCanvas: savedCanvas,
            requestToken: requestToken,
            currentRegionID: currentRegionID,
            drawingCanvasSession: drawingCanvasSession,
            currentSavedCanvases: currentSavedCanvases,
            canOpenTargetRegion: canOpenRegionByID(savedCanvas.regionID)
        ) {
        case let .navigate(payload):
            navigateToMapForLibraryRequest(.canvas(payload), openRegionImmediately: true)
        case let .promptToSave(pendingNavigation, saveName):
            pendingLibraryCanvasNavigation = pendingNavigation
            libraryCanvasSaveName = saveName
            showsLibraryCanvasCloseDialog = true
            showsLibraryCanvasSaveDialog = false
        case let .showError(message):
            libraryNotice = message
        }
    }

    func requestLibraryRecordingOpen(
        _ savedRecording: SavedRouteRecording,
        startTrackingOnDisplay: Bool
    ) {
        libraryNotice = nil
        navigateToMapForLibraryRequest(
            makeLibraryRecordingOpenRequest(
                savedRecording,
                startTrackingOnDisplay: startTrackingOnDisplay
            ),
            openRegionImmediately: true
        )
    }

    func updateLibraryCanvasSaveName(_ value: String) {
        libraryCanvasSaveName = value
    }

    func consumeLibraryNotice() {
        libraryNotice = nil
    }

    func continuePendingLibraryCanvasNavigation(discardCurrentDraft: Bool) {
        guard let pendingNavigation = pendingLibraryCanvasNavigation else {
            return
        }

        resetPendingLibraryCanvasNavigationState()

        if !discardCurrentDraft {
            drawingCanvasSession.setDraft(
                drawingCanvasSession.snapshotCurrentDraft(),
                forRegionID: pendingNavigation.currentRegionID
            )
        }

        navigateToMapForLibraryRequest(.canvas(pendingNavigation.request), openRegionImmediately: true)
    }

    func dismissPendingLibraryCanvasNavigation() {
        resetPendingLibraryCanvasNavigationState()
    }

    func confirmPendingLibraryCanvasCloseSave() {
        guard let pendingNavigation = pendingLibraryCanvasNavigation else {
            return
        }

        let saveDecision = resolveCanvasCloseSaveDecision(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: pendingNavigation.currentSavedCanvases
        )

        guard saveDecision.shouldOverwriteCurrent else {
            showsLibraryCanvasCloseDialog = false
            showsLibraryCanvasSaveDialog = true
            return
        }

        do {
            let savedCanvas = try canvasRepository.saveCanvas(
                userID: user.id,
                regionID: pendingNavigation.currentRegionID,
                canvasID: drawingCanvasSession.currentCanvasSourceID,
                name: saveDecision.requestedName,
                notes: drawingCanvasSession.currentCanvasNotes,
                drawings: drawingCanvasSession.canvasState.snapshotDrawings()
            )
            drawingCanvasSession.currentCanvasSourceID = savedCanvas.id
            drawingCanvasSession.currentCanvasInfo = savedCanvas.info
            drawingCanvasSession.setDraft(
                drawingCanvasSession.snapshotCurrentDraft(
                    sourceCanvasID: savedCanvas.id,
                    name: savedCanvas.name,
                    notes: savedCanvas.notes
                ),
                forRegionID: pendingNavigation.currentRegionID
            )
            refreshSavedCanvases(for: activeCanvasRegionID)
            continuePendingLibraryCanvasNavigation(discardCurrentDraft: true)
        } catch {
            libraryNotice = LibraryMessages.failedToSavePlan
        }
    }

    func savePendingLibraryCanvasNavigation() {
        guard let pendingNavigation = pendingLibraryCanvasNavigation else {
            return
        }

        let requestedName = libraryCanvasSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }

        do {
            let savedCanvas = try canvasRepository.saveCanvas(
                userID: user.id,
                regionID: pendingNavigation.currentRegionID,
                canvasID: resolveCanvasIDForSave(
                    currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
                    currentCanvasName: drawingCanvasSession.currentCanvasName,
                    requestedName: requestedName
                ),
                name: requestedName,
                notes: drawingCanvasSession.currentCanvasNotes,
                drawings: drawingCanvasSession.canvasState.snapshotDrawings()
            )
            drawingCanvasSession.currentCanvasSourceID = savedCanvas.id
            drawingCanvasSession.currentCanvasInfo = savedCanvas.info
            drawingCanvasSession.setDraft(
                drawingCanvasSession.snapshotCurrentDraft(
                    sourceCanvasID: savedCanvas.id,
                    name: savedCanvas.name,
                    notes: savedCanvas.notes
                ),
                forRegionID: pendingNavigation.currentRegionID
            )
            refreshSavedCanvases(for: activeCanvasRegionID)
            showsLibraryCanvasSaveDialog = false
            continuePendingLibraryCanvasNavigation(discardCurrentDraft: true)
        } catch {
            libraryNotice = LibraryMessages.failedToSavePlan
        }
    }

    var activeExternalFileOpenRequest: ExternalFileOpenRequest? {
        pendingExternalFileOpenState.pendingRequest
    }

    var showsExternalFileOpenConfirmDialog: Bool {
        pendingExternalFileOpenState.showConfirmDialog && activeExternalFileOpenRequest != nil
    }

    func handleIncomingExternalFileOpen(
        action: String? = "view",
        url: URL?,
        mimeType: String? = nil,
        nowMilliseconds: Int64? = nil
    ) {
        externalFileOpenNotice = nil

        guard let url else {
            return
        }

        if isUnsupportedExternalFileOpen(action: action, url: url, mimeType: mimeType) {
            pendingExternalFileOpenState = PendingExternalFileOpenState()
            externalFileOpenNotice = "Unsupported file type."
            return
        }

        guard let parsedRequest = parseExternalFileOpenRequest(action: action, url: url, mimeType: mimeType) else {
            return
        }

        let now = nowMilliseconds ?? nowElapsedRealtimeMilliseconds()
        let isImmediateDuplicate =
            parsedRequest.requestToken == lastExternalFileOpenFingerprint &&
            now - lastExternalFileOpenAtMilliseconds < 1_000
        guard !isImmediateDuplicate else {
            return
        }

        lastExternalFileOpenFingerprint = parsedRequest.requestToken
        lastExternalFileOpenAtMilliseconds = now
        let request = ExternalFileOpenRequest(
            requestToken: "\(parsedRequest.requestToken)#\(nextExternalFileOpenRequestID)",
            url: parsedRequest.url,
            kind: parsedRequest.kind,
            mimeType: parsedRequest.mimeType,
            displayName: parsedRequest.displayName
        )
        nextExternalFileOpenRequestID += 1
        pendingExternalFileOpenState = enqueuePendingExternalFileOpenRequest(
            state: pendingExternalFileOpenState,
            request: request
        )
        advancePendingExternalFileOpenGateIfPossible()
    }

    func advancePendingExternalFileOpenGateIfPossible(
        userID: String? = nil,
        hasReadyRootRegion: Bool? = nil
    ) {
        let fallbackRequest = pendingExternalFileOpenState.pendingRequest
        let gateResult = advancePendingExternalFileOpenGate(
            state: pendingExternalFileOpenState,
            userID: userID ?? user.id,
            hasReadyRootRegion: hasReadyRootRegion ?? (rootNavRegion != nil)
        )
        pendingExternalFileOpenState = gateResult.state

        if gateResult.action == PendingExternalFileOpenGateAction.rejectSignInRequired {
            let request = gateResult.state.pendingRequest ?? fallbackRequest
            externalFileOpenNotice = signInRequiredExternalFileOpenMessage(request)
        }
    }

    func dismissPendingExternalFileOpenRequest() {
        pendingExternalFileOpenState = clearPendingExternalFileOpenRequest(state: pendingExternalFileOpenState)
    }

    func acceptPendingExternalFileOpenRequest() {
        externalFileOpenNotice = nil
        let confirmResult = confirmPendingExternalFileOpenRequest(state: pendingExternalFileOpenState)
        pendingExternalFileOpenState = confirmResult.state
        confirmedExternalFileOpenRequest = confirmResult.confirmedRequest
        if confirmResult.confirmedRequest != nil {
            showMapScreen()
        }
    }

    func dismissExternalFileOpenNotice() {
        externalFileOpenNotice = nil
    }

    func consumeConfirmedExternalFileOpenRequestIfMatching(requestToken: String) {
        confirmedExternalFileOpenRequest = yama.consumeConfirmedExternalFileOpenRequest(
            confirmedRequest: confirmedExternalFileOpenRequest,
            requestToken: requestToken
        )
    }

    func queueExternalMapOpenRequest(_ request: PendingExternalMapOpenRequest) {
        pendingExternalOpenRequest = request
        resolveMapSceneOpenRequestsIfPossible()
    }

    func consumeResolvedOpenAction() {
        switch resolvedOpenAction {
        case let .openCanvas(payload):
            if pendingLibraryOpenRequest?.requestToken == payload.requestToken {
                pendingLibraryOpenRequest = nil
            }
        case let .openRecording(payload):
            if pendingLibraryOpenRequest?.requestToken == payload.requestToken {
                pendingLibraryOpenRequest = nil
            }
        case .openImportedGeoJSON:
            pendingExternalOpenRequest = nil
        case .openImportedGPX:
            pendingExternalOpenRequest = nil
        case nil:
            break
        }
        resolvedOpenAction = nil
    }

    func canOpenRegionByID(_ regionID: String) -> Bool {
        let normalizedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedRegionID.isEmpty else {
            return false
        }

        if availableOnlineRegions.contains(where: { $0.id == normalizedRegionID }) {
            return true
        }

        return offlineRegions.contains(where: { $0.sourceRegionID == normalizedRegionID })
    }

    @discardableResult
    func openRegionByID(_ regionID: String) -> RegionOpenByIDResult {
        let normalizedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedRegionID.isEmpty else {
            return .unresolved
        }

        if let onlineRegion = availableOnlineRegions.first(where: { $0.id == normalizedRegionID }) {
            openOnlineRegionFromRegions(onlineRegion)
            return .online
        }

        if let offlineRegion = offlineRegions.first(where: { $0.sourceRegionID == normalizedRegionID }),
           let target = offlineRegion.selectedTarget {
            setMapReturnTab(selectedMainMenuTab)
            selectTarget(.offline(target))
            showMapScreen()
            return .offline
        }

        return .unresolved
    }

    private func resetPendingLibraryCanvasNavigationState() {
        pendingLibraryCanvasNavigation = nil
        showsLibraryCanvasCloseDialog = false
        showsLibraryCanvasSaveDialog = false
        libraryCanvasSaveName = ""
    }

    private func makeLibraryRecordingOpenRequest(
        _ savedRecording: SavedRouteRecording,
        startTrackingOnDisplay: Bool
    ) -> PendingLibraryMapOpenRequest {
        let request = PendingLibraryMapOpenRequest.recording(
            LibraryRecordingOpenPayload(
                requestToken: nextLibraryRequestToken,
                route: RouteDisplayPayload(
                    recordingID: savedRecording.id,
                    regionID: savedRecording.regionMetadata.regionID,
                    name: savedRecording.name,
                    pointCount: 0,
                    startTrackingOnDisplay: startTrackingOnDisplay
                )
            )
        )
        nextLibraryRequestToken += 1
        return request
    }

    private func navigateToMapForLibraryRequest(
        _ request: PendingLibraryMapOpenRequest,
        openRegionImmediately: Bool
    ) {
        if openRegionImmediately {
            let openResult = openRegionByID(request.regionID)
            guard openResult != .unresolved else {
                libraryNotice = LibraryMessages.unavailableRegion
                return
            }
        }

        pendingLibraryOpenRequest = request
        setMapReturnTab(.library)
        showMapScreen()
        resolveMapSceneOpenRequestsIfPossible()
    }

    private func refreshServerData(force: Bool) async {
        guard !isRefreshing else {
            return
        }

        if !force {
            if baseMapStyles.isEmpty, let cachedStyles = try? loadCachedStyles() {
                baseMapStyles = cachedStyles
            }
            if regionProviders.isEmpty, let cachedProviders = try? loadCachedRegions() {
                regionProviders = cachedProviders
                syncRegionBrowserState()
            }
            if offlineRegions.isEmpty {
                offlineRegions = await loadOfflineRegions().split.visible
            }
        }

        isLoadingInitial = regionProviders.isEmpty
        isRefreshing = true
        errorMessage = nil

        var errors: [String] = []

        do {
            baseMapStyles = try await refreshStyles()
        } catch {
            if baseMapStyles.isEmpty {
                errors.append("Failed to load base map styles")
            }
        }

        do {
            let result = try await refreshRegions()
            regionProviders = result.providers
            syncRegionBrowserState()
            if result.changed {
                preferredOnlineStyleIDsByRegion = [:]
            }
        } catch {
            if regionProviders.isEmpty {
                errors.append("Failed to load available regions")
            }
        }

        hasServerConnectionIssue = connectionMonitor?.hasConnectionIssue ?? false
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        isLoadingInitial = false
        isRefreshing = false
        runSceneOpenEffects()
        advancePendingExternalFileOpenGateIfPossible()
        persistSessionSnapshot()
    }

    private func consumePendingRouteDisplayIfPossible() {
        guard let pendingRequest = routeDisplay.pendingRequest,
              let displayedRoute = resolveDisplayedRoute(
                from: pendingRequest,
                selectedTarget: selectedTarget
              ) else {
            return
        }

        routeDisplay = MapRouteDisplayState(displayedRoute: displayedRoute)
    }

    private var activeStyleBucket: StyleStateBucket {
        switch selectedTarget {
        case .offline:
            offlineStyleBucket
        case .online, .none:
            onlineStyleBucket
        }
    }

    private func replaceActiveLayerGroups(_ layerGroups: [String: LayerGroup]) {
        switch selectedTarget {
        case .online:
            onlineStyleBucket = onlineStyleBucket.withLayerGroups(layerGroups)
        case .offline:
            offlineStyleBucket = offlineStyleBucket.withLayerGroups(layerGroups)
        case nil:
            break
        }
    }

    private func persistOverrides(
        for layerOverrideKey: String,
        groups: [String: LayerGroup],
        groupIDs: Set<String>
    ) {
        for groupID in groupIDs {
            guard let group = groups[groupID] else {
                continue
            }
            updateLayerGroupOverride(
                layerOverrideKey: layerOverrideKey,
                groupID: groupID,
                visible: group.visible,
                opacity: group.opacity
            )
        }
    }

    private func resolveMapSceneOpenRequestsIfPossible() {
        resolvedOpenAction = resolveMapSceneOpenAction(
            libraryRequest: pendingLibraryOpenRequest,
            externalRequest: pendingExternalOpenRequest,
            selectedTarget: selectedTarget
        )
    }

    private func runSceneOpenEffects() {
        switch selectedTarget {
        case .online:
            offlineRegionOpenEffect = nil
            guard let onlineRegion = selectedOnlineRegion else {
                onlineRegionOpenEffect = nil
                return
            }

            let resolvedEffect = resolveOnlineRegionOpenEffect(
                onlineRegion: onlineRegion,
                baseMapStyles: baseMapStyles,
                preferredStyleID: preferredOnlineStyleIDsByRegion[onlineRegion.id],
                previousMapOpenKey: lastMapOpenKey,
                savedCamera: getSavedCamera(for: MapOpenKey(onlineRegionID: onlineRegion.id)),
                endpoints: ServerEndpointBuilder(environmentProvider: runtimeServerEnvironment)
            )
            onlineRegionOpenEffect = resolvedEffect
            if let styleSelection = resolvedEffect?.styleSelection {
                onlineStyleBucket = onlineStyleBucket.withRequestedStyle(styleSelection)
            } else {
                onlineStyleBucket = onlineStyleBucket.clearingRequestedStyle()
            }
            if let resolvedEffect {
                lastMapOpenKey = resolvedEffect.mapOpenKey
            }
            consumePendingRouteDisplayIfPossible()
            resolveMapSceneOpenRequestsIfPossible()
        case let .offline(offlineTarget):
            onlineRegionOpenEffect = nil
            let resolvedEffect = resolveOfflineRegionOpenEffect(
                offlineTarget: offlineTarget,
                previousMapOpenKey: lastMapOpenKey,
                savedCamera: getSavedCamera(for: MapOpenKey(target: .offline(offlineTarget)))
            )
            offlineRegionOpenEffect = resolvedEffect
            if let styleSelection = resolvedEffect?.styleSelection {
                offlineStyleBucket = offlineStyleBucket.withRequestedStyle(styleSelection)
            } else {
                offlineStyleBucket = offlineStyleBucket.clearingRequestedStyle()
            }
            if let resolvedEffect {
                lastMapOpenKey = resolvedEffect.mapOpenKey
            }
            consumePendingRouteDisplayIfPossible()
            resolveMapSceneOpenRequestsIfPossible()
        case nil:
            onlineRegionOpenEffect = nil
            offlineRegionOpenEffect = nil
            consumePendingRouteDisplayIfPossible()
            resolveMapSceneOpenRequestsIfPossible()
        }
    }

    private var currentLayerOverrideKey: String? {
        switch selectedTarget {
        case .online:
            guard let onlineRegionOpenEffect else {
                return nil
            }
            return resolveLayerOverrideKey(
                mapOpenKey: onlineRegionOpenEffect.mapOpenKey,
                styleID: onlineRegionOpenEffect.styleSelection?.styleID,
                styleURI: onlineRegionOpenEffect.styleSelection?.styleURI
            )
        case .offline:
            guard let offlineRegionOpenEffect else {
                return nil
            }
            return resolveLayerOverrideKey(
                mapOpenKey: offlineRegionOpenEffect.mapOpenKey,
                styleID: offlineRegionOpenEffect.styleSelection.styleID,
                styleURI: offlineRegionOpenEffect.styleSelection.styleURI
            )
        case nil:
            return nil
        }
    }

    private func coordinateDrawingSessionForRegionOpen(target: SelectedMapTarget?) {
        let nextMapOpenKey = MapOpenKey(target: target)
        if shouldDiscardWorkInProgressForRegionOpen(
            previousMapOpenKey: drawingCanvasSession.lastOpenedMapRegionKey.flatMap(MapOpenKey.init(rawValue:)),
            nextMapOpenKey: nextMapOpenKey
        ) {
            resetDrawingSessionForRegionOpen(
                drawingCanvasSession: drawingCanvasSession,
                clearTrackedLine: { [weak self] in self?.clearDisplayedRoutePreservingPendingRequest() },
                discardCurrentDraft: true,
                uiDrawingCanvasVisible: sceneUIState.isDrawingCanvasVisible,
                setActivityState: { [weak self] activityState in
                    guard let self else { return }
                    self.sceneUIState = self.sceneUIState.changingActivity(to: activityState)
                },
                setDrawingCanvasVisible: { [weak self] isVisible in
                    guard let self else { return }
                    self.sceneUIState = self.sceneUIState.settingDrawingCanvasVisible(isVisible)
                },
                setPendingDiscardedCanvasRegionID: { [weak self] in self?.pendingDiscardedCanvasRegionID = $0 },
                dismissPresentedCanvasUI: { [weak self] in
                    guard let self else { return }
                    self.sceneUIState = self.sceneUIState.clearingPresentation()
                },
                setSkipDraftRestoreForNextRegionLoad: { [weak self] in self?.skipDraftRestoreForNextRegionLoad = $0 }
            )
        }
        drawingCanvasSession.lastOpenedMapRegionKey = nextMapOpenKey?.rawValue
    }

    private func syncCanvasSessionForSelectedRegionChange() {
        syncCanvasSessionRegionChange(
            activeCanvasRegionID: activeCanvasRegionID,
            pendingDiscardedCanvasRegionID: pendingDiscardedCanvasRegionID,
            skipDraftRestoreForNextRegionLoad: skipDraftRestoreForNextRegionLoad,
            drawingCanvasSession: drawingCanvasSession,
            cacheCurrentDraft: { [weak self] in
                guard let self else { return }
                cacheCurrentDraft(drawingCanvasSession: self.drawingCanvasSession, regionID: $0)
            },
            refreshSavedCanvases: { [weak self] regionID in
                self?.refreshSavedCanvases(for: regionID)
            },
            loadDraftForRegion: { [weak self] regionID in
                self?.clearDisplayedRoutePreservingPendingRequest()
                self?.drawingCanvasSession.loadDraftForRegion(regionID)
            },
            clearPendingDiscardedCanvasRegionID: { [weak self] in self?.pendingDiscardedCanvasRegionID = nil },
            clearSkipDraftRestoreForNextRegionLoad: { [weak self] in self?.skipDraftRestoreForNextRegionLoad = false }
        )
    }

    private func refreshSavedCanvases(for regionID: String?) {
        guard let regionID else {
            savedCanvases = []
            return
        }

        savedCanvases = (try? canvasRepository.loadCanvases(userID: user.id, regionID: regionID)) ?? []
    }

    private func persistSessionSnapshot() {
        let snapshot = MapSessionSnapshot(
            selectedTarget: selectedTarget,
            selectedMainMenuTab: selectedMainMenuTab == .regions ? nil : selectedMainMenuTab,
            mapReturnTab: mapReturnTab == .regions ? nil : mapReturnTab,
            selectedRegionsTab: selectedRegionsTab == .online ? nil : selectedRegionsTab,
            lastMapOpenKey: lastMapOpenKey?.rawValue,
            lastViewedCamera: lastViewedCamera,
            savedCamerasByMapKey: savedCamerasByMapKey,
            savedLayerOverridesByKey: savedLayerOverridesByKey,
            savedAllowLayeringByKey: savedAllowLayeringByKey,
            preferredOnlineStyleIDsByRegion: preferredOnlineStyleIDsByRegion
        )
        try? mapSessionStore.saveSnapshot(snapshot)
    }

    private func syncRegionBrowserState() {
        guard let rootNavRegion else {
            regionHistoryNames = []
            return
        }
        regionHistoryNames = collapseProviderOnlyHistory(
            rootName: rootNavRegion.name,
            resolvedHistory: resolveRegionHistory(
                root: rootNavRegion,
                historyNames: resolveRegionPathNames(root: rootNavRegion, historyNames: regionHistoryNames)
            )
        )
    }

}
