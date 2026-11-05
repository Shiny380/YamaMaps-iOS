import Foundation
import Observation

func shouldQueueAutomaticActivitySync(
    state: ActivitySyncState?,
    hasActiveProEntitlement: Bool
) -> Bool {
    guard hasActiveProEntitlement else {
        return false
    }
    return state?.status != .remoteMissing
}

@MainActor
@Observable
final class MapShellController: CommunityMapOpenHandling {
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
    private(set) var remoteActivitySummaries: [ActivityCloudSummary] = []
    private(set) var activityContentRevision = 0
    private var restoringRemoteActivityIDs: Set<String> = []
    private var remoteActivityCache = ActivityRemoteCache.empty
    private var inferredRemoteActivityRegionIDs: [String: String] = [:]
    private var remotePlanCache = GeoJSONRemoteCache.empty

    private let mapSessionStore: any MapSessionStoring
    private let loadCachedRegions: CachedRegionsLoader
    private let refreshRegions: RegionsRefresher
    private let loadCachedStyles: CachedStylesLoader
    private let refreshStyles: StylesRefresher
    private let forceRefreshRegions: RegionsRefresher
    private let forceRefreshStyles: StylesRefresher
    private let loadOfflineRegions: OfflineRegionsLoader
    private let currentOfflineRegions: OfflineRegionsSnapshotLoader
    private let observeOfflineRegions: OfflineRegionsObserver
    private let createOfflineRegion: OfflineRegionCreator
    private let renameOfflineRegion: OfflineRegionRenamer
    private let deleteOfflineRegion: OfflineRegionDeleter
    private let connectionMonitor: ServerConnectionMonitor?
    private let runtimeServerEnvironment: RuntimeServerEnvironment
    private let canvasRepository: CanvasRepository
    private let activityRemoteCacheStore = ActivityRemoteCacheStore()
    private let geoJSONRemoteCacheStore: GeoJSONRemoteCacheStore
    private let authenticatedHTTPClient: SharedAuthenticatedHTTPClient?
    private let subscriptionsEnabled: Bool
    let entitlementsStore: EntitlementsStore
    @ObservationIgnored
    private lazy var subscriptionCoordinator: SubscriptionCoordinator? = {
        guard subscriptionsEnabled, let client = authenticatedHTTPClient else {
            return nil
        }
        return SubscriptionCoordinator(
            userID: user.id,
            configuration: SubscriptionCoordinator.defaultConfiguration(),
            storeKit: StoreKitSubscriptionClientAdapter(),
            syncRepository: AppleSubscriptionSyncRepository(client: client),
            queue: SubscriptionSyncQueueStore(),
            entitlementsStore: entitlementsStore,
            onEntitlementsChanged: { [weak self] in
                self?.handleEntitlementsChanged()
            }
        )
    }()
    @ObservationIgnored
    private var communityLoadTask: Task<Void, Never>?
    private let mapUIPreferencesStore: MapUIPreferencesStore
    let tutorialCoordinator: TutorialCoordinator
    private let nowElapsedRealtimeMilliseconds: ElapsedRealtimeProvider

    @ObservationIgnored
    private lazy var geoJSONCloudAPI: GeoJSONCloudAPI? = authenticatedHTTPClient.map { client in
        GeoJSONCloudAPI(client: client)
    }

    var geoJSONSharingDataSource: GeoJSONCloudAPI? {
        geoJSONCloudAPI
    }

    @ObservationIgnored
    private lazy var activityCloudAPI: ActivityCloudAPI? = authenticatedHTTPClient.map { client in
        ActivityCloudAPI(client: client)
    }

    @ObservationIgnored
    private lazy var activitySyncCoordinator: ActivitySyncCoordinator? = activityCloudAPI.map { api in
        ActivitySyncCoordinator(store: ActivitySyncStore(), cloud: api)
    }

    @ObservationIgnored
    private lazy var publishedGeoJSONAPI: PublishedGeoJSONAPI? = authenticatedHTTPClient.map { client in
        PublishedGeoJSONAPI(client: client)
    }


    @ObservationIgnored
    lazy var geoJSONSyncCoordinator: GeoJSONSyncCoordinator? = {
        guard let geoJSONCloudAPI else {
            return nil
        }
        return GeoJSONSyncCoordinator(
            canvasStore: canvasRepository,
            cloudDataSource: geoJSONCloudAPI,
            onChangeToken: { [weak self] _ in
                self?.refreshSavedCanvasesForSelectedRegion()
                Task { [weak self] in
                    await self?.refreshLibraryContent()
                }
            },
            onShareLinkAccessLost: { [weak self] canvasID, documentID in
                self?.handleShareLinkAccessLost(
                    canvasID: canvasID,
                    documentID: documentID
                )
            }
        )
    }()

    @ObservationIgnored
    lazy var libraryStore = LibraryStore(
        userID: user.id,
        canvasRepository: canvasRepository,
        reconciler: geoJSONSyncCoordinator
    )

    @ObservationIgnored
    lazy var canvasPublishController: CanvasPublishController? = {
        guard let geoJSONCloudAPI else {
            return nil
        }
        return CanvasPublishController(
            canvasStore: canvasRepository,
            publishDataSource: geoJSONCloudAPI
        )
    }()

    @ObservationIgnored
    private lazy var profileRepository: ProfileRepository? = {
        guard let client = try? SupabaseClientProvider.shared.requireClient() else {
            return nil
        }
        return ProfileRepository(
            remote: SupabaseProfileRemoteDataSource(
                client: client,
                connectionMonitor: connectionMonitor
            )
        )
    }()

    var publicProfileRepository: (any ProfileDataRepository)? {
        profileRepository
    }

    @ObservationIgnored
    lazy var communityScreenModel: CommunityScreenModel? = {
        guard let publishedGeoJSONAPI else {
            return nil
        }
        let model = CommunityScreenModel(
            publishedDataSource: publishedGeoJSONAPI,
            canvasStore: canvasRepository,
            avatarDataSource: profileRepository,
            queueMapOpenRequest: { [communityMapOpenRouter] request in
                communityMapOpenRouter.queueMapOpenRequest(request)
            }
        )
        model.applyContext(
            userID: user.id,
            currentRegionFilter: resolveCurrentCommunityRegionFilter()
        )
        if effectiveNonMapTab == .community {
            communityLoadTask?.cancel()
            communityLoadTask = Task { [weak model] in
                await model?.ensureLoaded()
            }
        }
        return model
    }()

    @ObservationIgnored
    lazy var profileScreenModel: ProfileScreenModel? = {
        guard let profileRepository else {
            return nil
        }
        return ProfileScreenModel(
            user: user,
            repository: profileRepository
        )
    }()

    private(set) var regionProviders: [MapRegionProvider] = []
    private(set) var baseMapStyles: [MapStyle] = []
    private(set) var offlineRegions: [OfflineRegionListItem] = []
    private(set) var regionHistoryNames: [String] = []
    private(set) var pinnedOnlineRegions: [PinnedOnlineRegion] = []
    private(set) var activeShellRoute: AppShellRoute = .mainMenu
    private(set) var selectedMainMenuTab: MainMenuTab = .regions
    private(set) var mapReturnTab: MainMenuTab = .regions
    private var effectiveNonMapTab: MainMenuTab {
        guard selectedMainMenuTab == .map else {
            return selectedMainMenuTab
        }
        return mapReturnTab == .map ? .regions : mapReturnTab
    }
    private(set) var selectedRegionsTab: RegionsTab = .online
    private(set) var selectedTarget: SelectedMapTarget?
    private(set) var regionNavigationNonce: Int = 0
    var hasServerConnectionIssue: Bool {
        connectionMonitor?.hasConnectionIssue ?? false
    }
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
    private(set) var pendingCommunityOpenRequest: PendingCommunityMapOpenRequest?
    private(set) var pendingCloudOnlyPlanOpenRequest: PendingCloudOnlyPlanMapOpenRequest?
    private(set) var pendingCloudActivityOpenRequest: PendingCloudActivityMapOpenRequest?
    private(set) var pendingExternalFileOpenState = PendingExternalFileOpenState()
    private(set) var confirmedExternalFileOpenRequest: ExternalFileOpenRequest?
    private(set) var resolvedOpenAction: ResolvedMapSceneOpenAction?
    private(set) var savedCanvases: [SavedCanvas] = []
    var libraryContentContextID: String {
        let offlineIDs = offlineRegions.map(\.id).joined(separator: "|")
        return [user.id, rootNavRegion?.id ?? "none", offlineIDs].joined(separator: "#")
    }
    private(set) var pendingCanvasCloseAction: PendingCanvasCloseAction?
    private(set) var showsLibraryCanvasCloseDialog = false
    private(set) var showsLibraryCanvasSaveDialog = false
    private(set) var libraryCanvasSaveName = ""
    private(set) var libraryCloudOnlyPlanSaveChoice: CloudOnlyPlanSaveChoice = .updateCloud
    private(set) var librarySyncCopyToCloud = false
    private(set) var pendingDiscardedCanvasRegionID: String?
    private(set) var skipDraftRestoreForNextRegionLoad = false
    private(set) var onlineStyleBucket = StyleStateBucket()
    private(set) var offlineStyleBucket = StyleStateBucket()
    private(set) var externalFileOpenNotice: String?
    private(set) var shareLinkOpenNotice: String?
    private(set) var libraryNotice: String?
    private(set) var proFeaturePrompt: ProFeaturePrompt?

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
    private var activeShareLinkOpenKey: String?
    private var offlineRegionObservationTask: Task<Void, Never>?
    private let communityMapOpenRouter: CommunityMapOpenRouter

    init(
        user: User,
        mapSessionStore: any MapSessionStoring,
        connectionMonitor: ServerConnectionMonitor? = nil,
        runtimeServerEnvironment: RuntimeServerEnvironment? = nil,
        mapUIPreferencesStore: MapUIPreferencesStore? = nil,
        tutorialProgressStore: TutorialProgressStore? = nil,
        canvasRepository: CanvasRepository? = nil,
        geoJSONRemoteCacheStore: GeoJSONRemoteCacheStore = .standard,
        loadCachedRegions: @escaping CachedRegionsLoader,
        refreshRegions: @escaping RegionsRefresher,
        loadCachedStyles: @escaping CachedStylesLoader,
        refreshStyles: @escaping StylesRefresher,
        forceRefreshRegions: RegionsRefresher? = nil,
        forceRefreshStyles: StylesRefresher? = nil,
        authenticatedHTTPClient: SharedAuthenticatedHTTPClient? = nil,
        entitlementsStore: EntitlementsStore? = nil,
        subscriptionsEnabled: Bool = true,
        loadOfflineRegions: @escaping OfflineRegionsLoader = { .empty },
        currentOfflineRegions: @escaping OfflineRegionsSnapshotLoader = { [] },
        observeOfflineRegions: @escaping OfflineRegionsObserver = { AsyncStream { $0.finish() } },
        createOfflineRegion: @escaping OfflineRegionCreator = { _ in [] },
        renameOfflineRegion: @escaping OfflineRegionRenamer = { _, _ in [] },
        deleteOfflineRegion: @escaping OfflineRegionDeleter = { _ in [] },
        communityMapOpenRouter: CommunityMapOpenRouter? = nil,
        nowElapsedRealtimeMilliseconds: @escaping ElapsedRealtimeProvider = {
            Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        }
    ) {
        let resolvedRuntimeServerEnvironment = runtimeServerEnvironment ?? .shared
        let resolvedMapUIPreferencesStore = mapUIPreferencesStore ?? MapUIPreferencesStore()
        let resolvedTutorialProgressStore = tutorialProgressStore ?? TutorialProgressStore()
        let resolvedCanvasRepository = canvasRepository ?? CanvasRepository()
        let resolvedCommunityMapOpenRouter = communityMapOpenRouter ?? CommunityMapOpenRouter()
        let resolvedEntitlementsStore = entitlementsStore ?? EntitlementsStore()

        self.user = user
        self.mapSessionStore = mapSessionStore
        self.connectionMonitor = connectionMonitor
        self.runtimeServerEnvironment = resolvedRuntimeServerEnvironment
        self.canvasRepository = resolvedCanvasRepository
        self.geoJSONRemoteCacheStore = geoJSONRemoteCacheStore
        self.authenticatedHTTPClient = authenticatedHTTPClient
        self.subscriptionsEnabled = subscriptionsEnabled
        self.entitlementsStore = resolvedEntitlementsStore
        self.mapUIPreferencesStore = resolvedMapUIPreferencesStore
        self.tutorialCoordinator = TutorialCoordinator(
            userID: user.id,
            progressStore: resolvedTutorialProgressStore
        )
        self.loadCachedRegions = loadCachedRegions
        self.refreshRegions = refreshRegions
        self.loadCachedStyles = loadCachedStyles
        self.refreshStyles = refreshStyles
        self.forceRefreshRegions = forceRefreshRegions ?? refreshRegions
        self.forceRefreshStyles = forceRefreshStyles ?? refreshStyles
        self.loadOfflineRegions = loadOfflineRegions
        self.currentOfflineRegions = currentOfflineRegions
        self.observeOfflineRegions = observeOfflineRegions
        self.createOfflineRegion = createOfflineRegion
        self.renameOfflineRegion = renameOfflineRegion
        self.deleteOfflineRegion = deleteOfflineRegion
        self.communityMapOpenRouter = resolvedCommunityMapOpenRouter
        self.nowElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds
        let cachedActivityRemoteCache = (try? activityRemoteCacheStore.load(userID: user.id)) ?? .empty
        self.remoteActivityCache = cachedActivityRemoteCache
        self.remoteActivitySummaries = cachedActivityRemoteCache.entries.map(\.summary)
        self.inferredRemoteActivityRegionIDs = activityInferredRegionIDs(entries: cachedActivityRemoteCache.entries)
        self.remotePlanCache = (try? geoJSONRemoteCacheStore.load(userID: user.id)) ?? .empty

        let restoredSnapshot = (try? mapSessionStore.loadSnapshot()) ?? nil
        self.selectedTarget = restoredSnapshot?.selectedTarget
        self.selectedMainMenuTab = .regions
        self.mapReturnTab = restoredSnapshot?.mapReturnTab ?? .regions
        self.selectedRegionsTab = restoredSnapshot?.selectedRegionsTab ?? .online
        self.pinnedOnlineRegions = resolvedMapUIPreferencesStore.storedPinnedOnlineRegions()
        self.lastMapOpenKey = restoredSnapshot?.lastMapOpenKey.flatMap(MapOpenKey.init(rawValue:))
        self.lastViewedCamera = restoredSnapshot?.lastViewedCamera
        self.savedCamerasByMapKey = restoredSnapshot?.savedCamerasByMapKey ?? [:]
        self.savedLayerOverridesByKey = restoredSnapshot?.savedLayerOverridesByKey ?? [:]
        self.savedAllowLayeringByKey = restoredSnapshot?.savedAllowLayeringByKey ?? [:]
        self.preferredOnlineStyleIDsByRegion = restoredSnapshot?.preferredOnlineStyleIDsByRegion ?? [:]

        let initialActionDockSide = resolvedMapUIPreferencesStore.storedActionDockSide() ?? restoredSnapshot?.actionDockSide ?? .bottomRight
        let initialActiveColorPreset = resolvedMapUIPreferencesStore.storedActiveColorPreset() ?? .teal
        let initialAutomaticActivitySync = resolvedMapUIPreferencesStore.storedAutomaticActivitySync()
        let initialServerBaseURL = (try? resolvedRuntimeServerEnvironment.currentServerBaseURLString()) ?? ""
        self.settingsState = SettingsScreenState(
            userID: user.id,
            userEmail: user.email,
            actionDockSide: initialActionDockSide,
            activeColorPreset: initialActiveColorPreset,
            automaticActivitySync: initialAutomaticActivitySync,
            currentServerBaseURL: initialServerBaseURL,
            showsDebugServerOverride: resolvedRuntimeServerEnvironment.isRuntimeOverrideEnabled
        )
        self.sceneUIState = MapSceneUIState(actionDockSide: initialActionDockSide)
        refreshSavedCanvasesForSelectedRegion()
        // An offline target contains its style URI and metadata in the saved
        // snapshot. Restore it immediately without waiting for any I/O.
        if selectedTarget?.kind == .offline {
            runSceneOpenEffects()
        }
        startOfflineRegionObservation()
    }

    convenience init(
        user: User,
        unauthorizedNotifier: UnauthorizedNotifier,
        mapSessionStore: (any MapSessionStoring)? = nil,
        communityMapOpenRouter: CommunityMapOpenRouter? = nil
    ) {
        let resolvedMapSessionStore = mapSessionStore ?? MapSessionStore(userID: user.id)
        let resolvedCommunityMapOpenRouter = communityMapOpenRouter ?? CommunityMapOpenRouter()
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
        let entitlementsStore = EntitlementsStore(
            repository: EntitlementsRepository(client: client),
            userID: user.id,
            cacheStore: EntitlementsCacheStore()
        )
        let offlineRegionsRepository = OfflineRegionsRepository.shared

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
            forceRefreshRegions: {
                try await availableRegionsRepository.refreshRegions(forceRefresh: true)
            },
            forceRefreshStyles: {
                try await baseMapStylesRepository.refreshStyles(forceRefresh: true)
            },
            authenticatedHTTPClient: client,
            entitlementsStore: entitlementsStore,
            subscriptionsEnabled: SubscriptionFeature.isEnabled,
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
            },
            communityMapOpenRouter: resolvedCommunityMapOpenRouter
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

    var resolvedPinnedOnlineRegions: [ResolvedPinnedOnlineRegion] {
        pinnedOnlineRegions.compactMap { resolveOnlineRegionPin($0, in: regionProviders) }
    }

    private var browsingProviderID: String? {
        guard let providerNode = regionHistory.dropFirst().first else { return nil }
        return regionProviders.first { providerRegionID($0.id) == providerNode.id }?.id
    }

    func isOnlineRegionPinned(_ region: NavRegion, providerID: String? = nil) -> Bool {
        guard let pin = makeOnlineRegionPin(
            for: region, in: regionProviders, providerID: providerID ?? browsingProviderID
        ) else { return false }
        return pinnedOnlineRegions.contains { sameOnlineRegionPin($0, pin) }
    }

    private func updatePinnedOnlineRegions(_ pins: [PinnedOnlineRegion]) {
        guard pins != pinnedOnlineRegions else { return }
        pinnedOnlineRegions = pins
        mapUIPreferencesStore.savePinnedOnlineRegions(pins)
    }

    func togglePinnedOnlineRegion(_ region: NavRegion, providerID: String? = nil) {
        guard let pin = makeOnlineRegionPin(
            for: region, in: regionProviders, providerID: providerID ?? browsingProviderID
        ) else { return }
        updatePinnedOnlineRegions(toggleOnlineRegionPin(pin, in: pinnedOnlineRegions))
    }

    func reorderPinnedOnlineRegions(fromOffsets source: IndexSet, toOffset destination: Int) {
        updatePinnedOnlineRegions(moveVisibleOnlineRegionPins(
            pinnedOnlineRegions, providers: regionProviders, fromOffsets: source, toOffset: destination
        ))
    }

    func unpinOnlineRegion(_ pin: PinnedOnlineRegion) {
        updatePinnedOnlineRegions(pinnedOnlineRegions.filter { !sameOnlineRegionPin($0, pin) })
    }

    func removePinnedOnlineRegions(atOffsets offsets: IndexSet) {
        updatePinnedOnlineRegions(removeVisibleOnlineRegionPins(
            pinnedOnlineRegions, providers: regionProviders, atOffsets: offsets
        ))
    }

    private func reconcilePinnedOnlineRegions() {
        updatePinnedOnlineRegions(reconcileOnlineRegionPins(pinnedOnlineRegions, with: regionProviders))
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

    var selectedOfflineRegion: OfflineRegionListItem? {
        guard case let .offline(target) = selectedTarget else {
            return nil
        }
        return offlineRegions.first { $0.id == target.offlineRegionID }
    }

    var entitlements: UserEntitlements {
        entitlementsStore.current
    }

    var isEntitlementsLoading: Bool {
        entitlementsStore.isLoading
    }

    var areSubscriptionsEnabled: Bool {
        subscriptionsEnabled
    }

    var hasActiveProEntitlement: Bool {
        entitlements.hasActivePro
    }

    var subscriptionPurchaseState: SubscriptionPurchaseState {
        subscriptionCoordinator?.state ?? .unavailable("Subscriptions are unavailable.")
    }

    var subscriptionStatus: String {
        guard hasActiveProEntitlement else {
            return "Free"
        }
        guard let expiresAt = entitlements.expiresAt else {
            return "Pro"
        }
        return "Pro until \(expiresAt.formatted(date: .abbreviated, time: .omitted))"
    }

    func deleteAccount() async throws {
        guard let authenticatedHTTPClient else {
            throw AccountDeletionError.unavailable
        }
        try await AccountDeletionRepository(
            client: authenticatedHTTPClient,
            authorizer: LocalAccountDeletionAuthorizer()
        ).deleteAccount()
        AccountLocalDataCleaner(
            canvasRepository: canvasRepository,
            mapSessionStore: mapSessionStore
        ).clear(userID: user.id)
        entitlementsStore.clear()
    }

    func presentSubscriptionOptions() {
        guard subscriptionsEnabled else {
            return
        }
        proFeaturePrompt = .subscription
        Task { await subscriptionCoordinator?.preparePaywall() }
    }

    func startSubscriptions() {
        subscriptionCoordinator?.start()
    }

    func stopSubscriptions() {
        subscriptionCoordinator?.stop()
    }

    func refreshSubscriptionsOnForeground() async {
        guard let subscriptionCoordinator else {
            return
        }
        await subscriptionCoordinator.retryPendingSyncs()
    }

    func purchaseSubscription() async {
        await subscriptionCoordinator?.purchase()
    }

    func restoreSubscription() async {
        await subscriptionCoordinator?.restore()
    }

    func retrySubscriptionVerification() async {
        await subscriptionCoordinator?.retryPendingSyncs()
        if !hasActiveProEntitlement {
            await subscriptionCoordinator?.preparePaywall()
        }
    }

    func canAccessRegion(_ region: NavRegion) -> Bool {
        EntitlementPolicy.canOpenRegion(region, entitlements: entitlements)
    }

    func isRegionLocked(_ region: NavRegion) -> Bool {
        EntitlementPolicy.isRegionLocked(region, entitlements: entitlements)
    }

    func canAccessOfflineRegion(_ region: OfflineRegionListItem) -> Bool {
        guard let sourceRegionID = region.sourceRegionID else {
            return true
        }
        guard let sourceRegion = availableOnlineRegions.first(where: { $0.id == sourceRegionID }) else {
            return true
        }
        return canAccessRegion(sourceRegion)
    }

    func canAccessLayerGroup(_ group: LayerGroup) -> Bool {
        EntitlementPolicy.canAccess(group.access, entitlements: entitlements)
    }

    func isLayerGroupLocked(_ group: LayerGroup) -> Bool {
        !canAccessLayerGroup(group)
    }

    func presentProFeaturePrompt(for region: NavRegion) {
        guard isRegionLocked(region) else {
            return
        }
        proFeaturePrompt = .region(name: region.name)
        Task { await subscriptionCoordinator?.preparePaywall() }
    }

    func presentProFeaturePrompt(for layerGroup: LayerGroup) {
        guard isLayerGroupLocked(layerGroup) else {
            return
        }
        sceneUIState = sceneUIState.clearingPresentation()
        proFeaturePrompt = .layer(name: layerGroup.label)
        Task { await subscriptionCoordinator?.preparePaywall() }
    }

    private func presentActivitySyncProFeaturePrompt() {
        proFeaturePrompt = .activitySync
        Task { await subscriptionCoordinator?.preparePaywall() }
    }

    func presentProFeaturePrompt(for sharingFeature: GeoJSONSharingProFeature) {
        switch sharingFeature {
        case .directSharing:
            proFeaturePrompt = .directSharing
        case .shareLinks:
            proFeaturePrompt = .shareLinks
        }
        Task { await subscriptionCoordinator?.preparePaywall() }
    }

    func dismissProFeaturePrompt() {
        proFeaturePrompt = nil
    }

    private func resolveCurrentCommunityRegionFilter() -> CommunityRegionFilter? {
        resolveCommunityRegionFilter(
            onlineRegion: selectedOnlineRegion,
            offlineRegion: selectedOfflineRegion
        )
    }

    private func scheduleCommunityContextSync(loadIfNeeded: Bool) {
        guard let model = communityScreenModel else {
            return
        }

        model.applyContext(
            userID: user.id,
            currentRegionFilter: resolveCurrentCommunityRegionFilter()
        )

        communityLoadTask?.cancel()
        guard loadIfNeeded else {
            communityLoadTask = nil
            return
        }

        communityLoadTask = Task { [weak model] in
            await model?.ensureLoaded()
        }
    }

    private func hydrateCachedServerDataIfNeeded() async {
        var shouldSyncCommunityContext = false

        if baseMapStyles.isEmpty, let cachedStyles = try? loadCachedStyles() {
            baseMapStyles = cachedStyles
        }
        if regionProviders.isEmpty, let cachedProviders = try? loadCachedRegions() {
            regionProviders = cachedProviders
            // Cached regions may be outdated; only prune pins after a successful server refresh.
            refreshRemoteActivityInferenceIfNeeded()
            refreshRemotePlanCacheInferenceIfNeeded()
            syncRegionBrowserState()
            shouldSyncCommunityContext = true
        }
        // Online styles can now resolve from local region/style caches.
        // Offline styles resolve directly from the persisted selected target.
        // Neither path waits for offline-pack enumeration or server requests.
        if selectedTarget != nil {
            runSceneOpenEffects()
        }
        if offlineRegions.isEmpty {
            offlineRegions = await loadOfflineRegions().split.visible
            shouldSyncCommunityContext = true
        }

        if shouldSyncCommunityContext {
            scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
        }
    }

    func loadServerDataIfNeeded() async {
        guard !hasLoadedInitialData else {
            return
        }
        hasLoadedInitialData = true

        // Verify subscription alongside cache bootstrap so cached Pro regions never render as locked.
        async let entitlementRefresh: Void = refreshEntitlements(force: false)
        await hydrateCachedServerDataIfNeeded()
        await entitlementRefresh
        await refreshServerData(force: true)
    }

    func reloadServerData() async {
        await refreshEntitlements(force: true)
        await refreshServerData(force: true)
        flushPendingCommunityMapOpenRequestIfPossible()
    }

    func refreshEntitlementsIfNeeded() async {
        await refreshEntitlements(force: false)
    }

    func refreshEntitlementsAfterSessionRecovery() async {
        await refreshEntitlements(force: true)
    }

    @discardableResult
    func flushPendingCommunityMapOpenRequestIfPossible() -> String? {
        communityMapOpenRouter.flushPendingRequestIfPossible()
    }

    func showMainMenu() {
        let destination: MainMenuTab
        if selectedMainMenuTab == .map {
            destination = mapReturnTab == .map ? .regions : mapReturnTab
        } else {
            destination = selectedMainMenuTab
        }
        selectMainMenuTab(destination)
    }

    func startMainMenuTutorial() {
        tutorialCoordinator.startIfEligible(TutorialDefinitions.mainMenuBasics, route: .mainMenu)
    }

    func returnToMainMenuFromMap() {
        showMainMenu()
    }

    func showMapScreen() {
        selectMainMenuTab(.map)
    }

    func openOnlineRegionFromRegions(_ region: NavRegion) {
        guard canAccessRegion(region),
              let target = SelectedOnlineMapTarget(regionID: region.id) else {
            return
        }
        selectTarget(.online(target))
        showMapScreen()
    }

    func openOfflineRegionFromRegions(_ region: OfflineRegionListItem) {
        guard canAccessOfflineRegion(region),
              let target = region.selectedTarget else {
            return
        }
        selectTarget(.offline(target))
        showMapScreen()
    }

    func refreshOfflineRegions() async {
        offlineRegions = await currentOfflineRegions()
        scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
    }

    func loadLibraryContentIfNeeded() async {
        await libraryStore.ensureLocalContent(
            availableRegionsRoot: rootNavRegion,
            offlineRegions: offlineRegions
        )
        await libraryStore.reconcileRemoteContent()
        refreshRemotePlanCacheInferenceIfNeeded()
        await reconcileActivityCloud()
    }

    func reconcileActivityCloud() async {
        guard let activitySyncCoordinator else { return }
        let recordings = RecordingGPXRepository().listAllSavedRecordings(forUserID: user.id)
        guard let result = try? await activitySyncCoordinator.reconcile(userID: user.id, recordings: recordings) else { return }
        updateRemoteActivityCache(with: result.remoteActivities)
        invalidateActivityPickerContent()
        await libraryStore.refreshLoadedLocalContent()
    }

    func queueAutomaticActivitySync() async {
        guard settingsState.automaticActivitySync, let activitySyncCoordinator else { return }
        for recording in RecordingGPXRepository().listAllSavedRecordings(forUserID: user.id) {
            let state = try? activitySyncCoordinator.syncState(userID: user.id, recording: recording)
            guard shouldQueueAutomaticActivitySync(
                state: state,
                hasActiveProEntitlement: hasActiveProEntitlement
            ) else {
                continue
            }
            _ = try? await activitySyncCoordinator.queueSync(userID: user.id, recording: recording)
        }
    }

    func reconcileAutomaticActivitySync() async {
        await queueAutomaticActivitySync()
    }

    func cloudOnlyPlans() -> [CloudOnlyPlanRow] {
        buildCloudOnlyPlanRows(
            cacheEntries: remotePlanCache.entries,
            localCanvases: (try? canvasRepository.loadAllCanvases(userID: user.id)) ?? [],
            regionLabelsByID: buildLibraryRegionLabels(
                availableRegionsRoot: rootNavRegion,
                offlineSources: buildLibraryOfflineRegionSources(offlineRegions: offlineRegions)
            )
        )
    }

    func cloudOnlyActivities() -> [CloudOnlyActivityRow] {
        guard let activitySyncCoordinator,
              let activities = try? activitySyncCoordinator.cloudOnlyActivities(
                userID: user.id,
                remoteActivities: remoteActivitySummaries
              ) else {
            return []
        }
        return buildCloudOnlyActivityRows(
            activities: activities,
            inferredRegionIDs: inferredRemoteActivityRegionIDs,
            regionLabelsByID: buildLibraryRegionLabels(
                availableRegionsRoot: rootNavRegion,
                offlineSources: buildLibraryOfflineRegionSources(offlineRegions: offlineRegions)
            )
        )
    }

    func openCloudPlanInMemory(_ row: CloudOnlyPlanRow) async throws {
        guard let geoJSONSyncCoordinator else {
            throw GeoJSONHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        let payload = try await geoJSONSyncCoordinator.loadCloudOnlyPlanPayload(
            summary: row.summary,
            fallbackRegionID: row.inferredRegionID
        )
        guard let regionID = resolvePlanTargetRegionID(
            storedRegionID: payload.regionID,
            drawings: payload.drawings
        ), openRegionByID(regionID) != .unresolved else {
            throw LibraryCloudOpenError(message: LibraryMessages.unavailableRegion)
        }
        pendingCloudOnlyPlanOpenRequest = PendingCloudOnlyPlanMapOpenRequest(
            requestToken: nextLibraryRequestToken,
            regionID: regionID,
            summary: row.summary,
            title: payload.canvasName,
            notes: payload.canvasNotes,
            drawings: payload.drawings
        )
        nextLibraryRequestToken += 1
        setMapReturnTab(.library)
        showMapScreen()
        resolveMapSceneOpenRequestsIfPossible()
    }

    func openCloudActivityInMemory(_ row: CloudOnlyActivityRow) async throws {
        guard hasActiveProEntitlement else {
            presentActivitySyncProFeaturePrompt()
            return
        }
        guard let activityCloudAPI else {
            throw ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        let gpx = try await activityCloudAPI.downloadGPX(activityID: row.activity.activityID)
        let route = try RecordingGPXRepository().importRouteBytes(
            sourceBytes: gpx,
            fileDisplayName: row.activity.name,
            availableRegionsRoot: rootNavRegion,
            fallbackRegionMetadata: row.inferredRegionID.flatMap(activityRegionMetadata)
        ).route
        guard let regionID = route.regionMetadata?.regionID,
              openRegionByID(regionID) != .unresolved else {
            throw LibraryCloudOpenError(message: LibraryMessages.unavailableRegion)
        }
        pendingCloudActivityOpenRequest = PendingCloudActivityMapOpenRequest(
            requestToken: nextLibraryRequestToken,
            regionID: regionID,
            source: CloudOnlyActivitySource(
                activity: row.activity,
                gpx: gpx,
                fallbackRegionMetadata: row.inferredRegionID.flatMap(activityRegionMetadata)
            ),
            route: route
        )
        nextLibraryRequestToken += 1
        setMapReturnTab(.library)
        showMapScreen()
        resolveMapSceneOpenRequestsIfPossible()
    }

    func restoreCloudPlan(_ summary: GeoJSONPrivateDocumentListItem) async throws -> SavedCanvas {
        guard let geoJSONSyncCoordinator else {
            throw GeoJSONHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        let restored = try await geoJSONSyncCoordinator.restoreCloudOnlyPlan(userID: user.id, summary: summary)
        await refreshLibraryContent()
        return restored
    }

    func createCanvasCopy(
        _ canvas: SavedCanvas,
        name: String,
        enableSync: Bool
    ) async throws -> SavedCanvas {
        guard canvas.canCopyOrExportCloudDocument else {
            throw GeoJSONSharedPlanError.copyRestricted
        }
        let copy: SavedCanvas
        if let geoJSONSyncCoordinator {
            copy = try geoJSONSyncCoordinator.createCanvasCopyAndScheduleSync(
                userID: user.id,
                source: canvas,
                name: name,
                enableSync: enableSync
            )
        } else {
            guard !enableSync else {
                throw SavedCanvasManagementUnavailableError()
            }
            copy = try canvasRepository.saveCanvas(
                userID: user.id,
                regionID: canvas.regionID,
                canvasID: nil,
                name: name,
                notes: canvas.notes,
                drawings: canvas.drawings
            )
        }
        refreshSavedCanvasesForSelectedRegion()
        await refreshLibraryContent()
        return copy
    }

    func refreshPlanSharingState() async {
        await refreshLibraryFromServerIfLoaded()
        refreshSavedCanvasesForSelectedRegion()
    }

    func saveCloudOnlyActivity(
        source: CloudOnlyActivitySource,
        requestedName: String,
        requestedNotes: String
    ) async throws -> SavedRouteRecording {
        guard let activitySyncCoordinator else {
            throw ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        let materializedRecording = try materializeCloudActivity(source)
        let repository = RecordingGPXRepository()
        let updated = try repository.updateSavedRecordingInfo(
            userID: user.id,
            recording: materializedRecording,
            requestedName: requestedName,
            requestedNotes: requestedNotes
        )
        _ = try? await activitySyncCoordinator.retrySync(userID: user.id, recording: updated)
        await reconcileActivityCloud()
        return updated
    }

    private func materializeCloudActivity(_ source: CloudOnlyActivitySource) throws -> SavedRouteRecording {
        guard let activitySyncCoordinator else {
            throw ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        let imported = try RecordingGPXRepository().importRouteData(
            userID: user.id,
            sourceData: source.gpx,
            fileDisplayName: source.activity.name,
            availableRegionsRoot: rootNavRegion,
            fallbackRegionMetadata: source.fallbackRegionMetadata
        )
        try activitySyncCoordinator.adoptRemoteActivity(
            userID: user.id,
            recording: imported.recording,
            activity: source.activity
        )
        return imported.recording
    }

    func restoreRemoteActivity(_ row: CloudOnlyActivityRow) async throws -> SavedRouteRecording? {
        guard hasActiveProEntitlement else {
            presentActivitySyncProFeaturePrompt()
            return nil
        }
        guard let activitySyncCoordinator, let activityCloudAPI else {
            throw ActivityHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        }
        guard restoringRemoteActivityIDs.insert(row.activity.activityID).inserted else {
            return nil
        }
        defer { restoringRemoteActivityIDs.remove(row.activity.activityID) }
        let recordings = RecordingGPXRepository().listAllSavedRecordings(forUserID: user.id)
        if let recording = try activitySyncCoordinator.linkedRecording(
            userID: user.id,
            activityID: row.activity.activityID,
            recordings: recordings
        ) {
            invalidateActivityPickerContent()
            return recording
        }
        let gpx = try await activityCloudAPI.downloadGPX(activityID: row.activity.activityID)
        let recording = try materializeCloudActivity(
            CloudOnlyActivitySource(
                activity: row.activity,
                gpx: gpx,
                fallbackRegionMetadata: row.inferredRegionID.flatMap(activityRegionMetadata)
            )
        )
        invalidateActivityPickerContent()
        await reconcileActivityCloud()
        return recording
    }

    private func invalidateActivityPickerContent() {
        activityContentRevision += 1
    }

    private func removeRemoteActivities(withIDs activityIDs: Set<String>) {
        guard !activityIDs.isEmpty else { return }
        updateRemoteActivityCache(with: remoteActivitySummaries.filter { !activityIDs.contains($0.activityID) })
    }

    private func updateRemoteActivityCache(with activities: [ActivityCloudSummary]) {
        let candidates = activityRegionBoundsCandidates()
        let updated = updatedActivityRemoteCache(
            existing: remoteActivityCache,
            activities: activities,
            candidates: candidates
        )
        let didChange = updated != remoteActivityCache
        remoteActivityCache = updated
        remoteActivitySummaries = updated.entries.map(\.summary)
        inferredRemoteActivityRegionIDs = activityInferredRegionIDs(entries: updated.entries)
        if didChange {
            try? activityRemoteCacheStore.save(updated, userID: user.id)
        }
    }

    private func refreshRemoteActivityInferenceIfNeeded() {
        updateRemoteActivityCache(with: remoteActivitySummaries)
    }

    private func refreshRemotePlanCacheInferenceIfNeeded() {
        let existing = (try? geoJSONRemoteCacheStore.load(userID: user.id)) ?? remotePlanCache
        let updated = updatedGeoJSONRemoteCache(
            existing: existing,
            summaries: existing.entries.map(\.summary),
            candidates: geoJSONRegionBoundsCandidates(root: rootNavRegion)
        )
        if updated != existing {
            try? geoJSONRemoteCacheStore.save(updated, userID: user.id)
        }
        remotePlanCache = updated
    }

    private func activityRegionBoundsCandidates() -> [MapRegionBoundsCandidate]? {
        guard rootNavRegion != nil else {
            return nil
        }
        return activityRegionInferenceCandidates(regions: availableOnlineRegions)
    }

    private func accessibleRegionBoundsCandidates() -> [MapRegionBoundsCandidate] {
        availableOnlineRegions.compactMap { region in
            guard !region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  canAccessRegion(region),
                  let bounds = region.bounds else {
                return nil
            }
            return MapRegionBoundsCandidate(regionID: region.id, bounds: bounds)
        }
    }

    private func activityRegionMetadata(_ regionID: String) -> RecordingRegionMetadata? {
        guard let region = availableOnlineRegions.first(where: { $0.id == regionID }),
              canAccessRegion(region) else {
            return nil
        }
        return RecordingRegionMetadata(
            regionID: region.id,
            regionName: region.name,
            regionSlug: nil,
            source: RecordingGPXRepository.importInferredRegionSource,
            bounds: region.bounds.map(RecordingRegionBounds.init)
        )
    }

    func activitySyncState(_ recording: SavedRouteRecording) -> ActivitySyncState? {
        try? activitySyncCoordinator?.syncState(userID: user.id, recording: recording)
    }

    func performActivitySyncAction(_ action: LibraryActivitySyncAction, recording: SavedRouteRecording) async throws -> Bool {
        guard action == .disable || hasActiveProEntitlement else {
            presentActivitySyncProFeaturePrompt()
            return false
        }
        do {
            switch action {
            case .enable:
                try await enableActivitySync(recording)
            case .retry:
                try await retryActivitySync(recording)
            case .disable:
                try await disableActivitySync(recording)
            }
            return true
        } catch let error as ActivityHTTPError {
            guard case .entitlementRequired = error else {
                throw error
            }
            presentActivitySyncProFeaturePrompt()
            Task { await refreshEntitlements(force: true) }
            return false
        }
    }

    func enableActivitySync(_ recording: SavedRouteRecording) async throws {
        guard let activitySyncCoordinator else { return }
        _ = try await activitySyncCoordinator.enableSync(userID: user.id, recording: recording)
    }

    func retryActivitySync(_ recording: SavedRouteRecording) async throws {
        guard let activitySyncCoordinator else { return }
        _ = try await activitySyncCoordinator.retrySync(userID: user.id, recording: recording)
    }

    func disableActivitySync(_ recording: SavedRouteRecording) async throws {
        guard let activitySyncCoordinator else { return }
        if let deletedActivityID = try await activitySyncCoordinator.disableSync(userID: user.id, recording: recording) {
            removeRemoteActivities(withIDs: [deletedActivityID])
            invalidateActivityPickerContent()
        }
    }

    func deleteSavedRecording(_ recording: SavedRouteRecording, deleteCloudCopy: Bool) async throws {
        _ = try RecordingGPXRepository().deleteSavedRecording(
            userID: user.id,
            recording: recording,
            deleteCloudCopy: deleteCloudCopy
        )
        if deleteCloudCopy, let activitySyncCoordinator {
            let deletedActivityIDs = try await activitySyncCoordinator.processPendingDeletes(userID: user.id)
            removeRemoteActivities(withIDs: Set(deletedActivityIDs))
        }
        invalidateActivityPickerContent()
        await refreshLibraryContent()
    }

    func refreshLibraryContent() async {
        await libraryStore.refreshLocalContent(
            availableRegionsRoot: rootNavRegion,
            offlineRegions: offlineRegions
        )
        refreshRemotePlanCacheInferenceIfNeeded()
    }

    func refreshLibraryFromServer() async {
        await libraryStore.ensureLocalContent(
            availableRegionsRoot: rootNavRegion,
            offlineRegions: offlineRegions
        )
        await libraryStore.reconcileRemoteContent()
        refreshRemotePlanCacheInferenceIfNeeded()
        await reconcileActivityCloud()
    }

    func refreshLibraryFromServerIfLoaded() async {
        await libraryStore.reconcileLoadedRemoteContent()
        refreshRemotePlanCacheInferenceIfNeeded()
        await reconcileActivityCloud()
    }

    private func startOfflineRegionObservation() {
        offlineRegionObservationTask?.cancel()
        offlineRegionObservationTask = Task { [weak self] in
            guard let self else {
                return
            }
            for await regions in observeOfflineRegions() {
                self.offlineRegions = regions
                self.scheduleCommunityContextSync(loadIfNeeded: self.effectiveNonMapTab == .community)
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
            scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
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
            scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
            return true
        } catch {
            errorMessage = "Failed to rename offline region"
            return false
        }
    }

    func deleteOfflineRegionFromRegions(_ region: OfflineRegionListItem) async {
        do {
            offlineRegions = try await deleteOfflineRegion(region)
            scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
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

    func handlePinnedOnlineRegionTap(_ pin: PinnedOnlineRegion) {
        guard !isEntitlementsLoading,
              let resolved = resolveOnlineRegionPin(pin, in: regionProviders) else { return }
        let region = resolved.region
        guard canAccessRegion(region) else {
            presentProFeaturePrompt(for: region)
            return
        }
        switch resolveOnlineRegionClickAction(region) {
        case .ignore:
            break
        case .openLeafRegion:
            openOnlineRegionFromRegions(region)
        case .navigateToSubRegion:
            guard let rootNavRegion,
                  let provider = regionProviders.first(where: { $0.id == pin.providerID }) else { return }
            regionHistoryNames = [rootNavRegion.name, provider.name] + resolved.path.map(\.name)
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
        guard !isEntitlementsLoading else {
            return .ignored
        }
        guard canAccessRegion(region) else {
            presentProFeaturePrompt(for: region)
            return .ignored
        }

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
        guard !isEntitlementsLoading else {
            return .ignored
        }
        guard canAccessRegion(region) else {
            presentProFeaturePrompt(for: region)
            return .ignored
        }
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
        scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
        runSceneOpenEffects()
        persistSessionSnapshot()
    }

    func selectMainMenuTab(_ tab: MainMenuTab) {
        let previousTab = selectedMainMenuTab
        let nextRoute: AppShellRoute = tab == .map ? .map : .mainMenu
        let didChangeTab = previousTab != tab
        let didChangeRoute = activeShellRoute != nextRoute

        if tab == .map, previousTab != .map {
            mapReturnTab = previousTab
        }

        selectedMainMenuTab = tab
        activeShellRoute = nextRoute

        if didChangeRoute {
            tutorialCoordinator.dismissForRouteChange()
        }

        switch tab {
        case .regions:
            startMainMenuTutorial()
        case .community:
            scheduleCommunityContextSync(loadIfNeeded: true)
        case .map:
            if selectedTarget != nil {
                tutorialCoordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)
            }
        case .library, .profile:
            break
        }

        if didChangeTab || didChangeRoute {
            persistSessionSnapshot()
        }
    }

    func setMapReturnTab(_ tab: MainMenuTab) {
        guard tab != .map, mapReturnTab != tab else {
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

    func resetSavedCameras() {
        lastViewedCamera = nil
        savedCamerasByMapKey = [:]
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
        guard let targetGroup = currentGroups[groupID],
              canAccessLayerGroup(targetGroup) else {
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
        guard let layerOverrideKey = currentLayerOverrideKey,
              let targetGroup = activeStyleBucket.layerGroups[groupID],
              canAccessLayerGroup(targetGroup) else {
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
        if activityState == .draw {
            tutorialCoordinator.startIfEligible(TutorialDefinitions.planningBasics, route: .planning)
        } else {
            tutorialCoordinator.dismissForRouteChange()
        }
    }

    var activeCanvasRegionID: String? {
        selectedTarget?.canonicalRegionID
    }

    func refreshSavedCanvasesForSelectedRegion() {
        refreshSavedCanvases(for: activeCanvasRegionID)
    }

    @discardableResult
    func saveActiveCanvas(
        name: String,
        notes: String? = nil,
        overwriteCanvasID: String? = nil,
        intent: CanvasSaveIntent = .standard
    ) async throws -> SavedCanvas? {
        guard let regionID = activeCanvasRegionID else {
            return nil
        }

        let requestedNotes = notes ?? drawingCanvasSession.currentCanvasNotes
        let drawings = drawingCanvasSession.canvasState.snapshotDrawings()

        if case .createCopy = intent {
            let sourceCanvasID = overwriteCanvasID ?? drawingCanvasSession.currentCanvasSourceID
            let sourceCanvas = try sourceCanvasID.flatMap { canvasID in
                try canvasRepository.loadCanvas(
                    userID: user.id,
                    regionID: regionID,
                    canvasID: canvasID
                )
            }
            let canCopyOrExport = sourceCanvas?.canCopyOrExportCloudDocument
                ?? drawingCanvasSession.currentCloudOnlyPlanSource?.summary.canCopyOrExport
                ?? true
            guard canCopyOrExport else {
                throw GeoJSONSharedPlanError.copyRestricted
            }
        }

        let savedCanvas: SavedCanvas
        switch intent {
        case .updateCloudOnly(let source):
            guard let coordinator = geoJSONSyncCoordinator else {
                throw GeoJSONHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
            }
            savedCanvas = try coordinator.saveCloudOnlyCanvasAndScheduleSync(
                userID: user.id,
                regionID: regionID,
                source: source,
                name: name,
                notes: requestedNotes,
                drawings: drawings
            )
        case .standard, .createCopy:
            let syncNewCanvas: Bool
            if case let .createCopy(syncToCloud) = intent {
                syncNewCanvas = syncToCloud
            } else {
                syncNewCanvas = false
            }
            let canvasIDForSave: String?
            if case .createCopy = intent {
                canvasIDForSave = nil
            } else {
                canvasIDForSave = overwriteCanvasID
            }
            if let coordinator = geoJSONSyncCoordinator {
                savedCanvas = try await coordinator.saveCanvasAndScheduleSync(
                    userID: user.id,
                    regionID: regionID,
                    canvasID: canvasIDForSave,
                    name: name,
                    notes: requestedNotes,
                    drawings: drawings,
                    syncNewCanvas: syncNewCanvas
                )
            } else {
                savedCanvas = try canvasRepository.saveCanvas(
                    userID: user.id,
                    regionID: regionID,
                    canvasID: canvasIDForSave,
                    name: name,
                    notes: requestedNotes,
                    drawings: drawings
                )
            }
        }
        applySavedCanvasAfterSave(savedCanvas, regionID: regionID)
        await refreshLibraryContent()
        return savedCanvas
    }

    func deleteSavedCanvas(_ savedCanvas: SavedCanvas) async throws {
        try await deleteSavedCanvas(savedCanvas, deleteCloudCopy: true)
    }

    func deleteSavedCanvas(_ savedCanvas: SavedCanvas, deleteCloudCopy: Bool) async throws {
        if !deleteCloudCopy {
            preserveCloudOnlyPlan(savedCanvas)
        }
        if deleteCloudCopy, let coordinator = geoJSONSyncCoordinator {
            _ = try await coordinator.disableSync(
                userID: user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            )
        }
        try canvasRepository.deleteCanvas(userID: user.id, regionID: savedCanvas.regionID, canvasID: savedCanvas.id)
        detachDeletedCanvasFromDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            regionID: savedCanvas.regionID,
            deletedCanvasID: savedCanvas.id
        )
        refreshSavedCanvasesForSelectedRegion()
        await refreshLibraryContent()
    }

    private func preserveCloudOnlyPlan(_ savedCanvas: SavedCanvas) {
        guard !savedCanvas.isLinkOnlyCloudAccess,
              let documentID = savedCanvas.cloud.cloudDocumentID,
              let version = savedCanvas.cloud.cloudVersion else {
            return
        }
        try? GeoJSONRemoteCacheStore().upsert(
            userID: user.id,
            summary: GeoJSONPrivateDocumentListItem(
                documentID: documentID,
                ownerUserID: savedCanvas.cloud.ownerUserID ?? "",
                name: savedCanvas.name,
                version: version,
                permission: savedCanvas.cloud.directPermission
                    ?? savedCanvas.cloud.permission
                    ?? .manager,
                restrictions: savedCanvas.cloud.restrictions,
                sizeBytes: savedCanvas.cloud.cloudSizeBytes ?? 0,
                publishedSlug: savedCanvas.publish.publishedSlug
            ),
            inferredRegionID: savedCanvas.regionID
        )
    }

    private func applySavedCanvasAfterSave(_ savedCanvas: SavedCanvas, regionID: String) {
        drawingCanvasSession.currentCanvasSourceID = savedCanvas.id
        drawingCanvasSession.currentCloudOnlyPlanSource = nil
        drawingCanvasSession.currentCommunityPublishedAuthor = nil
        drawingCanvasSession.currentCanvasInfo = savedCanvas.info
        drawingCanvasSession.currentCanvasBaseline = CanvasDraftBaseline.fromSavedCanvas(savedCanvas)
        drawingCanvasSession.setDraft(
            drawingCanvasSession.snapshotCurrentDraft(
                sourceCanvasID: savedCanvas.id,
                name: savedCanvas.name,
                notes: savedCanvas.notes,
                baseline: CanvasDraftBaseline.fromSavedCanvas(savedCanvas)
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

    func requestCloseDrawingIfDirty(continueClose: @escaping @MainActor @Sendable () -> Void) {
        requestCanvasCloseIfDirty(
            drawingCanvasSession: drawingCanvasSession,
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

    func cachedProfileAvatarData(path: String?) -> Data? {
        profileRepository?.cachedAvatarData(path: path)
    }

    func refreshProfileAvatarData(path: String) async -> Data? {
        guard let profileRepository else {
            return nil
        }
        return try? await profileRepository.refreshAvatarData(path: path)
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
        drawingCanvasSession.currentCommunityPublishedAuthor = nil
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

    func updateSavedCanvasInfo(_ savedCanvas: SavedCanvas, title: String, notes: String) async throws -> SavedCanvas {
        let updatedCanvas: SavedCanvas
        if let coordinator = geoJSONSyncCoordinator {
            updatedCanvas = try await coordinator.saveCanvasAndScheduleSync(
                userID: user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id,
                name: title,
                notes: notes,
                drawings: savedCanvas.drawings
            )
        } else {
            updatedCanvas = try canvasRepository.saveCanvas(
                userID: user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id,
                name: title,
                notes: notes,
                drawings: savedCanvas.drawings
            )
        }
        syncSavedCanvasToDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            regionID: savedCanvas.regionID,
            savedCanvas: updatedCanvas
        )
        refreshSavedCanvasesForSelectedRegion()
        await refreshLibraryContent()
        return updatedCanvas
    }

    func applyManagedSavedCanvas(_ savedCanvas: SavedCanvas) {
        syncSavedCanvasToDrafts(
            drawingCanvasSession: drawingCanvasSession,
            activeCanvasRegionID: activeCanvasRegionID,
            regionID: savedCanvas.regionID,
            savedCanvas: savedCanvas
        )
        refreshSavedCanvasesForSelectedRegion()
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
        Task { [weak self] in
            await self?.refreshLibraryContent()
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
                layerOverrides: layerOverrides(for: currentLayerOverrideKey),
                activeMode: .online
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
                layerOverrides: layerOverrides(for: currentLayerOverrideKey),
                activeMode: .offline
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

    func setAutomaticActivitySync(_ enabled: Bool) {
        guard settingsState.automaticActivitySync != enabled else { return }
        guard !enabled || hasActiveProEntitlement else {
            presentActivitySyncProFeaturePrompt()
            return
        }
        settingsState = settingsState.settingAutomaticActivitySync(enabled)
        mapUIPreferencesStore.saveAutomaticActivitySync(enabled)
        if enabled {
            Task { await reconcileAutomaticActivitySync() }
        }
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

    func resetTutorials() {
        for tutorialID in TutorialID.allCases {
            tutorialCoordinator.reset(tutorialID)
        }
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

        if savedCanvas.cloud.syncStatus == .outOfDate {
            Task { [weak self] in
                await self?.applyAvailableUpdateAndOpen(savedCanvas)
            }
            return
        }

        requestResolvedLibraryCanvasOpen(savedCanvas)
    }

    private func applyAvailableUpdateAndOpen(_ savedCanvas: SavedCanvas) async {
        guard let geoJSONSyncCoordinator else {
            libraryNotice = "Couldn't update this plan right now."
            return
        }

        do {
            guard let updated = try await geoJSONSyncCoordinator.applyAvailableUpdate(
                userID: user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) else {
                libraryNotice = "Couldn't update this plan."
                return
            }

            refreshSavedCanvasesForSelectedRegion()
            await refreshLibraryContent()

            guard updated.cloud.syncStatus == .clean else {
                libraryNotice = updated.cloud.syncStatus == .conflict
                    ? "This plan changed locally and in the cloud. Resolve the conflict before opening."
                    : "Couldn't update this plan. Review its sync status and try again."
                return
            }

            requestResolvedLibraryCanvasOpen(updated)
        } catch {
            libraryNotice = "Couldn't update this plan. Check your connection and try again."
        }
    }

    private func requestResolvedLibraryCanvasOpen(_ savedCanvas: SavedCanvas) {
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
            targetRegionID: resolvePlanTargetRegionID(
                storedRegionID: savedCanvas.regionID,
                drawings: savedCanvas.drawings
            )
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
        startTrackingAfterDisplay: Bool
    ) {
        libraryNotice = nil
        navigateToMapForLibraryRequest(
            makeLibraryRecordingOpenRequest(
                savedRecording,
                startTrackingAfterDisplay: startTrackingAfterDisplay
            ),
            openRegionImmediately: true
        )
    }

    func updateLibraryCanvasSaveName(_ value: String) {
        libraryCanvasSaveName = value
    }

    func updateLibraryCloudOnlyPlanSaveChoice(_ value: CloudOnlyPlanSaveChoice) {
        libraryCloudOnlyPlanSaveChoice = value
    }

    func updateLibrarySyncCopyToCloud(_ value: Bool) {
        librarySyncCopyToCloud = value
    }

    var isSavingCloudOnlyPlanFromLibrary: Bool {
        drawingCanvasSession.currentCloudOnlyPlanSource != nil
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

    func confirmPendingLibraryCanvasCloseSave() async {
        guard let pendingNavigation = pendingLibraryCanvasNavigation else {
            return
        }

        let saveDecision = resolveCanvasCloseSaveDecision(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: pendingNavigation.currentSavedCanvases
        )

        guard saveDecision.shouldOverwriteCurrent,
              drawingCanvasSession.currentCloudOnlyPlanSource == nil else {
            showsLibraryCanvasCloseDialog = false
            showsLibraryCanvasSaveDialog = true
            return
        }

        do {
            _ = try await saveActiveCanvas(
                name: saveDecision.requestedName,
                notes: drawingCanvasSession.currentCanvasNotes,
                overwriteCanvasID: drawingCanvasSession.currentCanvasSourceID
            )
            continuePendingLibraryCanvasNavigation(discardCurrentDraft: true)
        } catch {
            libraryNotice = LibraryMessages.failedToSavePlan
        }
    }

    func savePendingLibraryCanvasNavigation() async {
        guard pendingLibraryCanvasNavigation != nil else {
            return
        }

        let requestedName = libraryCanvasSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }

        do {
            let intent = resolveCanvasSaveIntent(
                cloudOnlyPlanSource: drawingCanvasSession.currentCloudOnlyPlanSource,
                choice: libraryCloudOnlyPlanSaveChoice,
                syncCopyToCloud: librarySyncCopyToCloud
            )
            _ = try await saveActiveCanvas(
                name: requestedName,
                notes: drawingCanvasSession.currentCanvasNotes,
                overwriteCanvasID: resolveCanvasIDForSave(
                    currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
                    currentCanvasName: drawingCanvasSession.currentCanvasName,
                    requestedName: requestedName
                ),
                intent: intent
            )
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

    func handlePendingGeoJSONShareLink(
        _ link: PendingGeoJSONShareLink
    ) async -> Bool {
        let openKey = "\(link.documentID)|\(link.token)"
        guard activeShareLinkOpenKey != openKey else {
            return false
        }
        activeShareLinkOpenKey = openKey
        defer { activeShareLinkOpenKey = nil }

        shareLinkOpenNotice = nil
        await loadServerDataIfNeeded()
        guard rootNavRegion != nil else {
            return false
        }

        guard let geoJSONSyncCoordinator else {
            shareLinkOpenNotice = "Unable to open the shared plan right now."
            return false
        }

        do {
            let opened = try await geoJSONSyncCoordinator.openShareLink(
                userID: user.id,
                link: link
            )
            refreshSavedCanvasesForSelectedRegion()
            await refreshLibraryContent()
            requestLibraryCanvasOpen(opened)
            return true
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .notFound, .invalidRequest:
                refreshSavedCanvasesForSelectedRegion()
                await refreshLibraryContent()
                shareLinkOpenNotice = "This share link has expired or been revoked."
                return true
            case .networkFailure:
                shareLinkOpenNotice = "Unable to open the shared plan while offline."
                return false
            default:
                shareLinkOpenNotice = "Couldn't open shared plan."
                return false
            }
        } catch is GeoJSONShareLinkUnavailableError {
            refreshSavedCanvasesForSelectedRegion()
            await refreshLibraryContent()
            shareLinkOpenNotice = "This share link has expired or been revoked."
            return true
        } catch {
            shareLinkOpenNotice = error.localizedDescription
            return false
        }
    }

    func dismissShareLinkOpenNotice() {
        shareLinkOpenNotice = nil
    }

    private func handleShareLinkAccessLost(
        canvasID: String,
        documentID _: String
    ) {
        let wasActive = drawingCanvasSession.currentCanvasSourceID == canvasID
        let linkedDraftRegionIDs = drawingCanvasSession.wipCanvasesByRegion.compactMap {
            regionID, draft in
            draft.sourceCanvasID == canvasID ? regionID : nil
        }
        for regionID in linkedDraftRegionIDs {
            drawingCanvasSession.removeDraft(forRegionID: regionID)
        }

        if wasActive {
            drawingCanvasSession.clearActiveCanvas(resetHistory: true)
            sceneUIState = sceneUIState
                .clearingPresentation()
                .settingDrawingCanvasVisible(false)
                .changingActivity(to: .default)
            shareLinkOpenNotice = "This share link has expired or been revoked."
        }

        refreshSavedCanvasesForSelectedRegion()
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

    func requestCommunityMapOpen(_ request: PendingCommunityMapOpenRequest) -> String? {
        requestTransientCanvasMapOpen(request, returnTab: .community)
    }

    private func requestTransientCanvasMapOpen(
        _ request: PendingCommunityMapOpenRequest,
        returnTab: MainMenuTab
    ) -> String? {
        guard let targetRegionID = resolvePlanTargetRegionID(
            storedRegionID: request.regionID,
            drawings: request.drawings
        ), openRegionByID(targetRegionID) != .unresolved else {
            return LibraryMessages.unavailableRegion
        }

        pendingCommunityOpenRequest = PendingCommunityMapOpenRequest(
            requestToken: request.requestToken,
            regionID: targetRegionID,
            title: request.title,
            notes: request.notes,
            drawings: request.drawings,
            author: request.author
        )
        setMapReturnTab(returnTab)
        showMapScreen()
        resolveMapSceneOpenRequestsIfPossible()
        return nil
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
        case let .openCommunityCanvas(payload):
            if pendingCommunityOpenRequest?.requestToken == payload.requestToken {
                pendingCommunityOpenRequest = nil
            }
        case let .openCloudOnlyPlan(payload):
            if pendingCloudOnlyPlanOpenRequest?.requestToken == payload.requestToken {
                pendingCloudOnlyPlanOpenRequest = nil
            }
        case let .openCloudActivity(payload):
            if pendingCloudActivityOpenRequest?.requestToken == payload.requestToken {
                pendingCloudActivityOpenRequest = nil
            }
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

        if let onlineRegion = availableOnlineRegions.first(where: { $0.id == normalizedRegionID }) {
            return canAccessRegion(onlineRegion)
        }

        if let offlineRegion = offlineRegions.first(where: { $0.sourceRegionID == normalizedRegionID }) {
            return canAccessOfflineRegion(offlineRegion)
        }

        return false
    }

    func makePlanRegionResolver() -> PlanRegionResolver {
        var exactRegionIDs: [String: String] = [:]
        availableOnlineRegions.forEach { region in
            if !region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               canAccessRegion(region) {
                exactRegionIDs[region.id] = region.id
            }
        }
        offlineRegions.forEach { region in
            guard
                let sourceRegionID = region.sourceRegionID,
                !sourceRegionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                exactRegionIDs[sourceRegionID] == nil,
                canAccessOfflineRegion(region)
            else {
                return
            }
            exactRegionIDs[sourceRegionID] = sourceRegionID
        }

        return PlanRegionResolver(
            exactRegionIDs: exactRegionIDs,
            candidates: accessibleRegionBoundsCandidates()
        )
    }

    private func resolvePlanTargetRegionID(
        storedRegionID: String,
        drawings: [MapDrawing]
    ) -> String? {
        makePlanRegionResolver().resolve(storedRegionID: storedRegionID, drawings: drawings)
    }

    @discardableResult
    func openRegionByID(_ regionID: String) -> RegionOpenByIDResult {
        let normalizedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedRegionID.isEmpty else {
            return .unresolved
        }

        if let onlineRegion = availableOnlineRegions.first(where: { $0.id == normalizedRegionID }) {
            guard canAccessRegion(onlineRegion) else {
                return .unresolved
            }
            openOnlineRegionFromRegions(onlineRegion)
            return .online
        }

        if let offlineRegion = offlineRegions.first(where: { $0.sourceRegionID == normalizedRegionID }),
           canAccessOfflineRegion(offlineRegion),
           let target = offlineRegion.selectedTarget {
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
        libraryCloudOnlyPlanSaveChoice = .updateCloud
        librarySyncCopyToCloud = false
    }

    private func makeLibraryRecordingOpenRequest(
        _ savedRecording: SavedRouteRecording,
        startTrackingAfterDisplay: Bool
    ) -> PendingLibraryMapOpenRequest {
        let request = PendingLibraryMapOpenRequest.recording(
            LibraryRecordingOpenPayload(
                requestToken: nextLibraryRequestToken,
                route: RouteDisplayPayload(
                    recordingID: savedRecording.id,
                    regionID: savedRecording.regionMetadata.regionID,
                    name: savedRecording.name,
                    pointCount: 0,
                    startTrackingAfterDisplay: startTrackingAfterDisplay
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
            await hydrateCachedServerDataIfNeeded()
        }

        isLoadingInitial = regionProviders.isEmpty
        isRefreshing = true
        errorMessage = nil

        var errors: [String] = []

        do {
            baseMapStyles = try await (force ? forceRefreshStyles() : refreshStyles())
        } catch {
            if force || baseMapStyles.isEmpty {
                errors.append("Failed to load base map styles")
            }
        }

        do {
            let result = try await (force ? forceRefreshRegions() : refreshRegions())
            regionProviders = result.providers
            reconcilePinnedOnlineRegions()
            refreshRemoteActivityInferenceIfNeeded()
            refreshRemotePlanCacheInferenceIfNeeded()
            syncRegionBrowserState()
            scheduleCommunityContextSync(loadIfNeeded: effectiveNonMapTab == .community)
            if result.changed {
                preferredOnlineStyleIDsByRegion = [:]
            }
        } catch {
            if force || regionProviders.isEmpty {
                errors.append("Failed to load available regions")
            }
        }

        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        isLoadingInitial = false
        isRefreshing = false
        reconcileEntitlementAccess()
        runSceneOpenEffects()
        advancePendingExternalFileOpenGateIfPossible()
        persistSessionSnapshot()
    }

    func handleEntitlementsChanged() {
        refreshRemoteActivityInferenceIfNeeded()
        reconcileEntitlementAccess()
        flushPendingCommunityMapOpenRequestIfPossible()
        if hasActiveProEntitlement {
            Task { await queueAutomaticActivitySync() }
        }
    }

    private func refreshEntitlements(force: Bool) async {
        let didChange = force
            ? await entitlementsStore.refresh()
            : await entitlementsStore.refreshIfNeeded()
        guard didChange else {
            return
        }
        handleEntitlementsChanged()
    }

    private func reconcileEntitlementAccess() {
        switch selectedTarget {
        case let .online(target):
            guard let onlineRegion = availableOnlineRegions.first(where: { $0.id == target.regionID }) else {
                return
            }
            guard !canAccessRegion(onlineRegion) else {
                return
            }
        case let .offline(target):
            guard let offlineRegion = offlineRegions.first(where: { $0.id == target.offlineRegionID }) else {
                return
            }
            guard !canAccessOfflineRegion(offlineRegion) else {
                return
            }
        case nil:
            return
        }

        selectTarget(nil)
        if activeShellRoute == .map {
            returnToMainMenuFromMap()
        }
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
        if let resolvedAction = resolveMapSceneOpenAction(
            libraryRequest: pendingLibraryOpenRequest,
            externalRequest: pendingExternalOpenRequest,
            selectedTarget: selectedTarget
        ) {
            resolvedOpenAction = resolvedAction
            return
        }

        if let communityAction = resolvePendingCommunityMapOpenAction(
            request: pendingCommunityOpenRequest,
            activeCanvasRegionID: selectedTarget?.canonicalRegionID
        ) {
            resolvedOpenAction = .openCommunityCanvas(
                CommunityCanvasOpenPayload(
                    requestToken: communityAction.requestToken,
                    regionID: communityAction.regionID,
                    title: communityAction.title,
                    notes: communityAction.notes,
                    drawings: communityAction.drawings,
                    author: communityAction.author
                )
            )
            return
        }

        if let request = pendingCloudOnlyPlanOpenRequest,
           selectedTarget?.canonicalRegionID == request.regionID {
            resolvedOpenAction = .openCloudOnlyPlan(
                CloudOnlyPlanMapOpenPayload(
                    requestToken: request.requestToken,
                    regionID: request.regionID,
                    summary: request.summary,
                    title: request.title,
                    notes: request.notes,
                    drawings: request.drawings
                )
            )
            return
        }

        if let request = pendingCloudActivityOpenRequest,
           selectedTarget?.canonicalRegionID == request.regionID {
            resolvedOpenAction = .openCloudActivity(
                CloudActivityMapOpenPayload(
                    requestToken: request.requestToken,
                    regionID: request.regionID,
                    source: request.source,
                    route: request.route
                )
            )
            return
        }

        resolvedOpenAction = nil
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
            selectedMainMenuTab: nil,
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
