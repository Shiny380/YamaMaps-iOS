import Foundation
import Observation

@MainActor
@Observable
final class MapShellController {
    typealias CachedRegionsLoader = () throws -> [MapRegionProvider]?
    typealias RegionsRefresher = () async throws -> RefreshAvailableRegionsResult
    typealias CachedStylesLoader = () throws -> [MapStyle]
    typealias StylesRefresher = () async throws -> [MapStyle]

    let user: User

    private let mapSessionStore: any MapSessionStoring
    private let loadCachedRegions: CachedRegionsLoader
    private let refreshRegions: RegionsRefresher
    private let loadCachedStyles: CachedStylesLoader
    private let refreshStyles: StylesRefresher
    private let connectionMonitor: ServerConnectionMonitor?
    private let runtimeServerEnvironment: RuntimeServerEnvironment
    private let mapUIPreferencesStore: MapUIPreferencesStore
    private let introSeenStore: IntroSeenStore

    private(set) var regionProviders: [MapRegionProvider] = []
    private(set) var baseMapStyles: [MapStyle] = []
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
    private(set) var settingsState: SettingsScreenState
    private(set) var pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?
    private(set) var pendingExternalOpenRequest: PendingExternalMapOpenRequest?
    private(set) var resolvedOpenAction: ResolvedMapSceneOpenAction?
    private(set) var onlineStyleBucket = StyleStateBucket()
    private(set) var offlineStyleBucket = StyleStateBucket()
    private(set) var showsIntroductionDialog = false
    private(set) var isCompletingIntroduction = false

    private var lastMapOpenKey: MapOpenKey?
    private var lastViewedCamera: SavedMapCamera?
    private var savedCamerasByMapKey: [String: SavedMapCamera]
    private var savedLayerOverridesByKey: [String: [String: LayerGroupOverride]]
    private var savedAllowLayeringByKey: [String: Bool]
    private var preferredOnlineStyleIDsByRegion: [String: String]
    private var hasLoadedInitialData = false

    init(
        user: User,
        mapSessionStore: any MapSessionStoring,
        connectionMonitor: ServerConnectionMonitor? = nil,
        runtimeServerEnvironment: RuntimeServerEnvironment = .shared,
        mapUIPreferencesStore: MapUIPreferencesStore = MapUIPreferencesStore(),
        introSeenStore: IntroSeenStore = IntroSeenStore(),
        loadCachedRegions: @escaping CachedRegionsLoader,
        refreshRegions: @escaping RegionsRefresher,
        loadCachedStyles: @escaping CachedStylesLoader,
        refreshStyles: @escaping StylesRefresher
    ) {
        self.user = user
        self.mapSessionStore = mapSessionStore
        self.connectionMonitor = connectionMonitor
        self.runtimeServerEnvironment = runtimeServerEnvironment
        self.mapUIPreferencesStore = mapUIPreferencesStore
        self.introSeenStore = introSeenStore
        self.loadCachedRegions = loadCachedRegions
        self.refreshRegions = refreshRegions
        self.loadCachedStyles = loadCachedStyles
        self.refreshStyles = refreshStyles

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
        let tokenStore = SecureTokenStore()
        let client = SharedAuthenticatedHTTPClient(
            tokenStore: tokenStore,
            unauthorizedNotifier: unauthorizedNotifier,
            connectionMonitor: connectionMonitor
        )
        MapLibreResourceNetworking.install(
            tokenStore: tokenStore,
            unauthorizedNotifier: unauthorizedNotifier,
            connectionMonitor: connectionMonitor
        )
        let availableRegionsRepository = AvailableRegionsRepository(client: client)
        let baseMapStylesRepository = BaseMapStylesRepository(client: client)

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
            uiState: sceneUIState,
            locationState: MapLocationState(),
            bearingBoxState: MapBearingBoxState(),
            isActionDockExpanded: false,
            currentCanvasName: sceneUIState.activityState == .draw ? "New / unsaved canvas" : nil,
            lineTrackingDisplay: nil,
            isLineTrackingActive: false,
            isRecordingStarted: false,
            isRecordingPaused: false,
            isFreehandActive: false
        )
    }

    var rootNavRegion: NavRegion? {
        buildAvailableRegionsRoot(from: regionProviders)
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
        guard let rootNavRegion else {
            return []
        }
        return flattenRegions(from: rootNavRegion.subRegions)
            .filter { $0.available && $0.subRegions.isEmpty && !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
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

        let normalized = normalizeExclusiveLayerGroups(currentGroups: activeStyleBucket.layerGroups)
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
        sceneUIState = sceneUIState.changingActivity(to: activityState)
    }

    func presentSheet(_ sheet: MapSceneSheet?) {
        if let sheet {
            sceneUIState = sceneUIState.presenting(sheet: sheet)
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

    func queueLibraryMapOpenRequest(_ request: PendingLibraryMapOpenRequest) {
        pendingLibraryOpenRequest = request
        resolveMapSceneOpenRequestsIfPossible()
    }

    func queueExternalMapOpenRequest(_ request: PendingExternalMapOpenRequest) {
        pendingExternalOpenRequest = request
        resolveMapSceneOpenRequestsIfPossible()
    }

    func consumeResolvedOpenAction() {
        switch resolvedOpenAction {
        case let .openCanvas(payload):
            if case let .canvas(request)? = pendingLibraryOpenRequest, request.requestToken == payload.requestToken {
                pendingLibraryOpenRequest = nil
            }
        case let .openRecording(payload):
            if case let .recording(request)? = pendingLibraryOpenRequest, request.requestToken == payload.requestToken {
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
                savedCamera: getSavedCamera(for: MapOpenKey(onlineRegionID: onlineRegion.id))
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

    private func flattenRegions(from regions: [NavRegion]) -> [NavRegion] {
        regions.flatMap { region in
            [region] + flattenRegions(from: region.subRegions)
        }
    }
}
