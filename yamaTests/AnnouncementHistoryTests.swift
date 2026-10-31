import Foundation
import Testing
@testable import yama

@MainActor
private final class HistoryRemoteStub: AnnouncementRemote {
    var cursor = 0
    var online = true
    var items: [Announcement] = []
    var pageRequests: [Int?] = []
    var acknowledgements: [Int] = []

    func readCursor() async throws -> Int {
        guard online else { throw URLError(.notConnectedToInternet) }
        return cursor
    }

    func fetchAnnouncements(after id: Int, limit: Int) async throws -> [Announcement] {
        guard online else { throw URLError(.notConnectedToInternet) }
        return Array(items.filter { $0.id > id }.prefix(limit))
    }

    func fetchHistory(through id: Int, before: Int?, limit: Int) async throws -> [Announcement] {
        guard online else { throw URLError(.notConnectedToInternet) }
        pageRequests.append(before)
        return Array(items.filter { item in
            item.id <= id && (before.map { item.id < $0 } ?? true) &&
                item.contentFormat == "markdown"
        }
        .sorted { $0.id > $1.id }
        .prefix(limit))
    }

    func acknowledge(_ id: Int) async throws -> Int {
        acknowledgements.append(id)
        return id
    }
}

@MainActor
struct AnnouncementHistoryTests {
    private func sample(_ id: Int, format: String = "markdown") -> Announcement {
        Announcement(
            id: id,
            title: "Announcement \(id)",
            summary: "Description",
            contentFormat: format,
            bodyMarkdown: format == "markdown" ? "**Body**" : nil,
            expiresAt: nil,
            minimumIOSBuild: nil
        )
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    @Test func historyFetchesDescendingPagesAndNeverAcknowledges() async throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        let remote = HistoryRemoteStub()
        remote.cursor = 45
        remote.items = (1...45).map { sample($0) }

        let history = AnnouncementHistoryController(
            userID: "history-user", store: store, remote: remote
        )
        await history.start()
        #expect(history.announcements.map(\.id) == Array((26...45).reversed()))
        #expect(history.hasMore)
        await history.loadMore()
        #expect(history.announcements.map(\.id) == Array((6...45).reversed()))
        await history.loadMore()
        #expect(history.announcements.map(\.id) == Array((1...45).reversed()))
        #expect(!history.hasMore)
        #expect(remote.pageRequests == [nil, 26, 6])
        #expect(remote.acknowledgements.isEmpty)

        let persisted = try await store.read(userID: "history-user")
        #expect(persisted.acknowledgedThrough == 45)
        #expect(persisted.pendingAcknowledgements.isEmpty)
        #expect(persisted.announcements.count == 45)

        remote.online = false
        let offline = AnnouncementHistoryController(
            userID: "history-user", store: AnnouncementLocalStore(directory: folder),
            remote: remote
        )
        await offline.start()
        #expect(offline.announcements.map(\.id) == Array((1...45).reversed()))
        #expect(offline.errorMessage != nil)
        #expect(remote.acknowledgements.isEmpty)
    }

    @Test func offlineHistoryIncludesLocallyAcknowledgedButUnsyncedItems() async throws {
        let folder = directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        let savedAnnouncements = [sample(1), sample(2)]
        try await store.update(userID: "offline-user") { state in
            state.merge(savedAnnouncements)
            state.recordAcknowledgement(1)
        }

        let remote = HistoryRemoteStub()
        remote.online = false
        let history = AnnouncementHistoryController(
            userID: "offline-user", store: store, remote: remote
        )
        await history.start()
        #expect(history.announcements.map(\.id) == [1])
        #expect(try await store.read(userID: "offline-user").pendingAcknowledgements == [1])
        #expect(remote.acknowledgements.isEmpty)
    }

    @Test func cachedHistoryFiltersUnacknowledgedAndUnsupportedHtml() {
        let cache = AnnouncementCacheState(
            acknowledgedThrough: 4,
            pendingAcknowledgements: [],
            announcements: [sample(5), sample(3), sample(2, format: "html"), sample(1)]
        )
        #expect(cachedAnnouncementHistory(cache).map(\.id) == [3, 1])
    }

    @Test func nextPageCursorUsesLastFetchedIDOnlyForFullPage() {
        let page = (1...20).reversed().map { sample($0) }
        #expect(historyNextBeforeID(page, limit: 20) == 1)
        #expect(historyNextBeforeID(Array(page.dropLast()), limit: 20) == nil)
        #expect(historyNextBeforeID([], limit: 20) == nil)
    }
}
