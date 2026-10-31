import Foundation
import Observation

let announcementHistoryPageSize = 20

/// History is bounded by the read cursor, but does not change it.
func cachedAnnouncementHistory(_ state: AnnouncementCacheState) -> [Announcement] {
    state.announcements
        .filter { $0.id <= state.acknowledgedThrough && $0.contentFormat == "markdown" }
        .sorted { $0.id > $1.id }
}

func historyNextBeforeID(_ page: [Announcement], limit: Int) -> Int? {
    page.count == limit ? page.last?.id : nil
}

/// A separate history reader: no calls to the acknowledgement RPC.
@MainActor
@Observable
final class AnnouncementHistoryController {
    private let userID: String
    private let store: AnnouncementLocalStore
    private let remote: any AnnouncementRemote

    @ObservationIgnored private var started = false
    @ObservationIgnored private var upperBound = 0
    private(set) var nextPageID: Int?

    private(set) var announcements: [Announcement] = []
    private(set) var isLoading = false
    private(set) var hasMore = false
    private(set) var errorMessage: String?

    init(
        userID: String,
        store: AnnouncementLocalStore = AnnouncementLocalStore(),
        remote: (any AnnouncementRemote)? = nil
    ) {
        self.userID = userID
        self.store = store
        self.remote = remote ?? SupabaseAnnouncementRemote(userID: userID)
    }

    func start() async {
        guard !started else { return }
        started = true

        do {
            let state = try await store.read(userID: userID)
            upperBound = state.acknowledgedThrough
            announcements = cachedAnnouncementHistory(state)
        } catch {
            errorMessage = "Unable to load saved announcements."
            return
        }
        await loadPage(reset: true)
    }

    func retry() async {
        guard !isLoading else { return }
        await loadPage(reset: nextPageID == nil)
    }

    func loadMore() async {
        guard hasMore, !isLoading, errorMessage == nil else { return }
        await loadPage(reset: false)
    }

    private func loadPage(reset: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            if reset {
                // An offline acknowledgement can exceed the last server cursor.
                let serverCursor = try await remote.readCursor()
                // Persist the server-confirmed cursor for later offline history
                // without submitting any acknowledgement RPC.
                let state = try await store.update(userID: userID) {
                    $0.confirmServerCursor(serverCursor)
                }
                upperBound = max(upperBound, state.acknowledgedThrough)
            }
            guard upperBound > 0 else {
                if reset { announcements = [] }
                nextPageID = nil
                hasMore = false
                return
            }

            let page = try await remote.fetchHistory(
                through: upperBound,
                before: reset ? nil : nextPageID,
                limit: announcementHistoryPageSize
            )

            // Persist bodies for later offline viewing. The cache update does
            // not touch the acknowledgement cursor or queued acknowledgements.
            try await store.update(userID: userID) { $0.merge(page) }
            if reset {
                announcements = page
            } else {
                var itemsByID = Dictionary(
                    uniqueKeysWithValues: announcements.map { ($0.id, $0) }
                )
                for item in page { itemsByID[item.id] = item }
                announcements = itemsByID.values.sorted { $0.id > $1.id }
            }
            nextPageID = historyNextBeforeID(page, limit: announcementHistoryPageSize)
            hasMore = nextPageID != nil
        } catch is CancellationError {
            // Page can be fetched again when the history screen reopens.
        } catch {
            errorMessage = "Unable to load announcements. Check your connection and retry."
        }
    }
}
