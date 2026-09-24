import Foundation
import Observation

protocol CommunityPublishedDataSource {
    func listPublishedDocuments(query: GeoJSONPublishedListQuery) async throws -> GeoJSONPublishedDocumentListResponse
    func getPublishedDocument(slug: String) async throws -> GeoJSONPublishedDocumentDetail
    func reportPublishedDocument(
        slug: String,
        requestBody: GeoJSONPublishedReportRequest
    ) async throws -> GeoJSONPublishedReportResponse
}

@MainActor
protocol CommunityAvatarDataSource {
    func cachedAvatarData(path: String?) -> Data?
    func refreshAvatarData(path: String) async throws -> Data
}

protocol CommunityCanvasLibraryStoring {
    func loadAllCanvases(userID: String) throws -> [SavedCanvas]
    @discardableResult
    func saveCanvas(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String,
        drawings: [MapDrawing],
        now: Int64
    ) throws -> SavedCanvas
}

extension PublishedGeoJSONAPI: CommunityPublishedDataSource {}
extension CanvasRepository: CommunityCanvasLibraryStoring {}
extension ProfileRepository: CommunityAvatarDataSource {}

struct CommunityInfoSheetState: Equatable, Sendable, Identifiable {
    let slug: String
    var isLoading: Bool = true
    var detail: GeoJSONPublishedDocumentDetail?
    var errorMessage: String?

    var id: String { slug }
}

struct CommunityReportSheetState: Equatable, Sendable, Identifiable {
    let slug: String
    let title: String
    var selectedReason: GeoJSONPublishedReportReason = .spam
    var details: String = ""
    var isSubmitting: Bool = false

    var id: String { slug }
}

enum CommunitySessionState: Equatable, Sendable {
    case unresolved
    case signedOut
    case signedIn(userID: String)

    var userID: String? {
        guard case let .signedIn(userID) = self else {
            return nil
        }
        return userID
    }

    var isSignedOut: Bool {
        if case .signedOut = self {
            return true
        }
        return false
    }

    var isUnresolved: Bool {
        if case .unresolved = self {
            return true
        }
        return false
    }
}

enum CommunityLoadState: Equatable, Sendable {
    case idle
    case initialLoading
    case loaded
    case refreshing
    case loadingMore
    case failed
}

@MainActor
@Observable
final class CommunityScreenModel {
    var titleQuery = ""
    var useRegionFilter = false
    var isFilterSheetPresented = false
    var items: [CommunityListItem] = []
    private(set) var loadState: CommunityLoadState = .idle
    var loadErrorMessage: String?
    var infoSheetState: CommunityInfoSheetState?
    var reportSheetState: CommunityReportSheetState?
    var activeActionSlug: String?
    var ownedPublishedSlugs: Set<String> = []
    var noticeMessage: String?
    private(set) var sessionState: CommunitySessionState = .unresolved
    private(set) var currentRegionFilter: CommunityRegionFilter?
    private(set) var authorAvatarDataByPath: [String: Data] = [:]

    private let publishedDataSource: any CommunityPublishedDataSource
    private let canvasStore: any CommunityCanvasLibraryStoring
    private let avatarDataSource: (any CommunityAvatarDataSource)?
    private let queueMapOpenRequest: (PendingCommunityMapOpenRequest) -> String?

    @ObservationIgnored
    private var nextOffset: Int?
    @ObservationIgnored
    private var nextOpenRequestToken = 1
    @ObservationIgnored
    private var cachedDetails: [String: GeoJSONPublishedDocumentDetail] = [:]
    @ObservationIgnored
    private var searchTask: Task<Void, Never>?
    @ObservationIgnored
    private var infoSheetTask: Task<Void, Never>?
    @ObservationIgnored
    private var infoSheetTaskGeneration = 0
    @ObservationIgnored
    private var openTask: Task<Void, Never>?
    @ObservationIgnored
    private var openTaskGeneration = 0
    @ObservationIgnored
    private var listRequestGeneration = 0
    @ObservationIgnored
    private var avatarLoadTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored
    private var needsReload = false

    init(
        publishedDataSource: any CommunityPublishedDataSource,
        canvasStore: any CommunityCanvasLibraryStoring,
        avatarDataSource: (any CommunityAvatarDataSource)? = nil,
        queueMapOpenRequest: @escaping (PendingCommunityMapOpenRequest) -> String?
    ) {
        self.publishedDataSource = publishedDataSource
        self.canvasStore = canvasStore
        self.avatarDataSource = avatarDataSource
        self.queueMapOpenRequest = queueMapOpenRequest
        self.nextOffset = 0
    }

    deinit {
        searchTask?.cancel()
        infoSheetTask?.cancel()
        openTask?.cancel()
        avatarLoadTasks.values.forEach { $0.cancel() }
    }

    var hasMoreResults: Bool {
        nextOffset != nil
    }

    var signedOut: Bool {
        sessionState.isSignedOut
    }

    var isContextLoading: Bool {
        sessionState.isUnresolved
    }

    var isInitialLoading: Bool {
        loadState == .initialLoading
    }

    var isRefreshing: Bool {
        loadState == .refreshing
    }

    var isLoadingMore: Bool {
        loadState == .loadingMore
    }

    var hasLoadedOnce: Bool {
        switch loadState {
        case .idle, .initialLoading:
            false
        case .loaded, .refreshing, .loadingMore, .failed:
            true
        }
    }

    var effectiveRegionFilter: CommunityRegionFilter? {
        useRegionFilter ? currentRegionFilter : nil
    }

    var trimmedTitleQuery: String {
        titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasActiveFilters: Bool {
        !trimmedTitleQuery.isEmpty || effectiveRegionFilter != nil
    }

    func avatarData(path: String?) -> Data? {
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else {
            return nil
        }
        return authorAvatarDataByPath[path] ?? avatarDataSource?.cachedAvatarData(path: path)
    }

    func loadAvatarData(path: String) async -> Data? {
        let normalizedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedPath.isEmpty else {
            return nil
        }
        if let cached = avatarData(path: normalizedPath) {
            return cached
        }
        guard let avatarDataSource else {
            return nil
        }
        do {
            let data = try await avatarDataSource.refreshAvatarData(path: normalizedPath)
            authorAvatarDataByPath[normalizedPath] = data
            return data
        } catch {
            return nil
        }
    }

    private var currentUserID: String? {
        sessionState.userID
    }

    func applyContext(
        userID: String?,
        currentRegionFilter: CommunityRegionFilter?
    ) {
        let normalizedUserID = userID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSessionState: CommunitySessionState = {
            guard let normalizedUserID, !normalizedUserID.isEmpty else {
                return .signedOut
            }
            return .signedIn(userID: normalizedUserID)
        }()
        let userChanged = sessionState.userID != resolvedSessionState.userID
        let filterChanged = self.currentRegionFilter != currentRegionFilter

        sessionState = resolvedSessionState
        self.currentRegionFilter = currentRegionFilter

        if sessionState.isSignedOut {
            resetForSignedOutContext()
            return
        }

        if userChanged || filterChanged {
            cancelInfoSheetTask()
            cancelOpenTask()
            needsReload = true
            cachedDetails = [:]
        }
    }

    func updateContext(
        userID: String?,
        currentRegionFilter: CommunityRegionFilter?,
        loadIfNeeded: Bool = true
    ) async {
        applyContext(userID: userID, currentRegionFilter: currentRegionFilter)
        await refreshOwnedPublishedSlugs()
        if loadIfNeeded {
            await ensureLoaded()
        }
    }

    func updateTitleQuery(_ value: String) {
        titleQuery = value
        scheduleDebouncedReload()
    }

    func updateUseRegionFilter(_ enabled: Bool) {
        guard useRegionFilter != enabled else {
            return
        }
        searchTask?.cancel()
        searchTask = nil
        useRegionFilter = enabled
        needsReload = true
        Task { await ensureLoaded() }
    }

    func presentFilterSheet() {
        isFilterSheetPresented = true
    }

    func dismissFilterSheet() {
        isFilterSheetPresented = false
    }

    func clearFilters() {
        searchTask?.cancel()
        searchTask = nil

        let normalizedTitleQuery = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hadSearchQuery = !normalizedTitleQuery.isEmpty
        let hadRegionFilter = useRegionFilter

        titleQuery = ""
        useRegionFilter = false

        guard hadSearchQuery || hadRegionFilter else {
            return
        }

        needsReload = true
        Task { await ensureLoaded() }
    }

    func refreshList() async {
        searchTask?.cancel()
        searchTask = nil
        needsReload = true
        await ensureLoaded(isManualRefresh: true)
    }

    func loadMoreIfNeeded(currentItem item: CommunityListItem) async {
        guard item.id == items.last?.id,
              let nextOffset,
              !isInitialLoading,
              !isRefreshing,
              !isLoadingMore,
              !signedOut else {
            return
        }

        let requestGeneration = listRequestGeneration
        let previousLoadState = loadState
        loadState = .loadingMore
        defer {
            if requestGeneration == listRequestGeneration {
                loadState = .loaded
            } else {
                loadState = previousLoadState
            }
        }

        do {
            let query = try buildCommunityListQuery(
                titleQuery: titleQuery,
                useRegionFilter: useRegionFilter,
                currentRegionFilter: currentRegionFilter,
                limit: communityPageSize,
                offset: nextOffset
            )
            let response = try await publishedDataSource.listPublishedDocuments(query: query)
            guard requestGeneration == listRequestGeneration else {
                return
            }
            let page = buildCommunityListPage(
                response: response,
                requestedLimit: query.limit,
                requestedOffset: nextOffset
            )
            items.append(contentsOf: page.items)
            primeAuthorAvatars(for: page.items)
            self.nextOffset = page.nextOffset
        } catch {
            guard requestGeneration == listRequestGeneration else {
                return
            }
            noticeMessage = error.localizedDescription
        }
    }

    func openInfoSheet(slug: String) {
        cancelInfoSheetTask()
        infoSheetState = CommunityInfoSheetState(slug: slug)
        infoSheetTaskGeneration += 1
        let generation = infoSheetTaskGeneration
        infoSheetTask = Task { [weak self] in
            await self?.runOpenInfoSheet(slug: slug, generation: generation)
        }
    }

    func dismissInfoSheet() {
        cancelInfoSheetTask()
        infoSheetState = nil
    }

    func showReportSheet(slug: String, title: String) {
        reportSheetState = CommunityReportSheetState(slug: slug, title: title)
    }

    func dismissReportSheet() {
        reportSheetState = nil
    }

    func updateReportReason(_ reason: GeoJSONPublishedReportReason) {
        reportSheetState?.selectedReason = reason
    }

    func updateReportDetails(_ details: String) {
        reportSheetState?.details = details
    }

    func submitReport() async {
        guard var state = reportSheetState,
              !state.isSubmitting else {
            return
        }

        state.details = state.details.trimmingCharacters(in: .whitespacesAndNewlines)
        state.isSubmitting = true
        reportSheetState = state

        do {
            _ = try await publishedDataSource.reportPublishedDocument(
                slug: state.slug,
                requestBody: GeoJSONPublishedReportRequest(
                    reason: state.selectedReason,
                    details: state.details.isEmpty ? nil : state.details
                )
            )
            reportSheetState = nil
            noticeMessage = "Report submitted."
        } catch {
            state.isSubmitting = false
            reportSheetState = state
            noticeMessage = error.localizedDescription
        }
    }

    func savePublishedDocumentToLocal(slug: String) async {
        guard let userID = currentUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !userID.isEmpty else {
            return
        }
        guard activeActionSlug == nil else {
            return
        }
        guard canSavePublishedDocumentToLocal(slug: slug, ownedPublishedSlugs: ownedPublishedSlugs) else {
            noticeMessage = "Can't save your own published plan to local."
            return
        }

        activeActionSlug = slug
        defer { activeActionSlug = nil }

        do {
            let detail = try await loadDetail(slug: slug)
            let payload = try parsePublishedCanvasPayload(detail: detail)
            _ = try canvasStore.saveCanvas(
                userID: userID,
                regionID: payload.regionID,
                canvasID: nil,
                name: payload.canvasName,
                notes: payload.canvasNotes,
                drawings: payload.drawings,
                now: Int64(Date().timeIntervalSince1970 * 1_000)
            )
            await refreshOwnedPublishedSlugs()
            noticeMessage = "Saved local copy."
        } catch {
            noticeMessage = error.localizedDescription
        }
    }

    func beginOpenPublishedDocumentOnMap(slug: String) {
        guard activeActionSlug == nil else {
            return
        }

        cancelOpenTask()
        openTaskGeneration += 1
        let generation = openTaskGeneration
        openTask = Task { [weak self] in
            await self?.runOpenPublishedDocumentOnMap(slug: slug, generation: generation)
        }
    }

    private func runOpenPublishedDocumentOnMap(slug: String, generation: Int) async {
        guard activeActionSlug == nil else {
            return
        }

        activeActionSlug = slug
        defer {
            if openTaskGeneration == generation {
                activeActionSlug = nil
                openTask = nil
            }
        }

        do {
            let detail = try await loadDetail(slug: slug)
            guard !Task.isCancelled, openTaskGeneration == generation else {
                return
            }
            let payload = try parsePublishedCanvasPayload(detail: detail)
            let request = PendingCommunityMapOpenRequest(
                requestToken: nextOpenRequestToken,
                regionID: payload.regionID,
                title: payload.canvasName,
                notes: payload.canvasNotes,
                drawings: payload.drawings,
                author: detail.author
            )
            guard !Task.isCancelled, openTaskGeneration == generation else {
                return
            }
            if let message = queueMapOpenRequest(request) {
                guard !Task.isCancelled, openTaskGeneration == generation else {
                    return
                }
                noticeMessage = message
                return
            }
            guard !Task.isCancelled, openTaskGeneration == generation else {
                return
            }
            nextOpenRequestToken += 1
        } catch {
            guard !Task.isCancelled, openTaskGeneration == generation else {
                return
            }
            noticeMessage = error.localizedDescription
        }
    }

    func dismissNotice() {
        noticeMessage = nil
    }

    private func runOpenInfoSheet(slug: String, generation: Int) async {
        do {
            let detail = try await loadDetail(slug: slug)
            guard !Task.isCancelled,
                  infoSheetTaskGeneration == generation,
                  infoSheetState?.slug == slug else {
                return
            }
            infoSheetState = CommunityInfoSheetState(
                slug: slug,
                isLoading: false,
                detail: detail
            )
        } catch {
            guard !Task.isCancelled,
                  infoSheetTaskGeneration == generation,
                  infoSheetState?.slug == slug else {
                return
            }
            infoSheetState = CommunityInfoSheetState(
                slug: slug,
                isLoading: false,
                errorMessage: error.localizedDescription
            )
        }

        if infoSheetTaskGeneration == generation {
            infoSheetTask = nil
        }
    }

    private func scheduleDebouncedReload() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else {
                return
            }
            self?.searchTask = nil
            self?.needsReload = true
            await self?.ensureLoaded()
        }
    }

    private func cancelInfoSheetTask() {
        infoSheetTaskGeneration += 1
        infoSheetTask?.cancel()
        infoSheetTask = nil
    }

    private func cancelOpenTask() {
        openTaskGeneration += 1
        openTask?.cancel()
        openTask = nil
        activeActionSlug = nil
    }

    private func refreshOwnedPublishedSlugs() async {
        guard let userID = currentUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !userID.isEmpty else {
            ownedPublishedSlugs = []
            return
        }

        do {
            ownedPublishedSlugs = findOwnedPublishedSlugs(canvases: try canvasStore.loadAllCanvases(userID: userID))
        } catch {
            ownedPublishedSlugs = []
        }
    }

    private func resetForSignedOutContext() {
        searchTask?.cancel()
        cancelInfoSheetTask()
        cancelOpenTask()
        items = []
        nextOffset = nil
        loadState = .idle
        loadErrorMessage = nil
        infoSheetState = nil
        reportSheetState = nil
        activeActionSlug = nil
        ownedPublishedSlugs = []
        noticeMessage = nil
        isFilterSheetPresented = false
        cachedDetails = [:]
        avatarLoadTasks.values.forEach { $0.cancel() }
        avatarLoadTasks = [:]
        authorAvatarDataByPath = [:]
        needsReload = false
    }

    func ensureLoaded(isManualRefresh: Bool = false) async {
        guard !sessionState.isUnresolved else {
            return
        }
        guard !signedOut else {
            resetForSignedOutContext()
            return
        }
        guard needsReload || !hasLoadedOnce || isManualRefresh else {
            return
        }

        await refreshOwnedPublishedSlugs()
        await reloadList(isManualRefresh: isManualRefresh)
        needsReload = false
    }

    private func reloadList(isManualRefresh: Bool = false) async {
        cachedDetails = isManualRefresh ? [:] : cachedDetails
        listRequestGeneration += 1
        let requestGeneration = listRequestGeneration
        let previousLoadState = loadState

        if sessionState.isSignedOut {
            resetForSignedOutContext()
            return
        }

        guard !sessionState.isUnresolved else {
            items = []
            nextOffset = nil
            loadState = .idle
            loadErrorMessage = nil
            return
        }

        loadState = hasLoadedOnce ? .refreshing : .initialLoading
        loadErrorMessage = nil

        do {
            let query = try buildCommunityListQuery(
                titleQuery: titleQuery,
                useRegionFilter: useRegionFilter,
                currentRegionFilter: currentRegionFilter,
                limit: communityPageSize,
                offset: 0
            )
            let response = try await publishedDataSource.listPublishedDocuments(query: query)
            guard requestGeneration == listRequestGeneration else {
                return
            }
            let page = buildCommunityListPage(
                response: response,
                requestedLimit: query.limit,
                requestedOffset: 0
            )
            items = page.items
            primeAuthorAvatars(for: page.items)
            nextOffset = page.nextOffset
            loadState = .loaded
        } catch {
            guard requestGeneration == listRequestGeneration else {
                return
            }
            if isCommunityListCancellationError(error) {
                loadState = previousLoadState
                return
            }
            items = []
            nextOffset = nil
            loadState = .failed
            loadErrorMessage = error.localizedDescription
        }
    }

    private func isCommunityListCancellationError(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if case let GeoJSONHTTPError.networkFailure(underlying) = error,
           underlying is CancellationError {
            return true
        }
        return false
    }

    private func primeAuthorAvatars(for pageItems: [CommunityListItem]) {
        guard let avatarDataSource else {
            return
        }

        let paths = Set(pageItems.compactMap { item -> String? in
            guard let path = item.author?.avatarPath?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !path.isEmpty else {
                return nil
            }
            return path
        })

        for path in paths {
            guard authorAvatarDataByPath[path] == nil,
                  avatarLoadTasks[path] == nil else {
                continue
            }

            if let cached = avatarDataSource.cachedAvatarData(path: path) {
                authorAvatarDataByPath[path] = cached
                continue
            }

            avatarLoadTasks[path] = Task { [weak self] in
                defer {
                    self?.avatarLoadTasks[path] = nil
                }
                do {
                    let data = try await avatarDataSource.refreshAvatarData(path: path)
                    guard !Task.isCancelled else {
                        return
                    }
                    self?.authorAvatarDataByPath[path] = data
                } catch {
                    // Avatar loading is best-effort; the row keeps its initials fallback.
                }
            }
        }
    }

    private func loadDetail(slug: String) async throws -> GeoJSONPublishedDocumentDetail {
        if let detail = cachedDetails[slug] {
            return detail
        }
        let detail = try await publishedDataSource.getPublishedDocument(slug: slug)
        cachedDetails[slug] = detail
        return detail
    }
}
