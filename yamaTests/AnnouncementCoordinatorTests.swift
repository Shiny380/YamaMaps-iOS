import Foundation
import Testing
@testable import yama

@MainActor
private final class AnnouncementRemoteStub: AnnouncementRemote {
    var items: [Announcement] = []
    var cursor = 0
    var isOnline = true
    var fetchedAfter: [Int] = []
    var acknowledged: [Int] = []

    func readCursor() async throws -> Int {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        return cursor
    }

    func fetchAnnouncements(after id: Int, limit: Int) async throws -> [Announcement] {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        fetchedAfter.append(id)
        return Array(items.filter { $0.id > id }.sorted { $0.id < $1.id }.prefix(limit))
    }

    func fetchHistory(through id: Int, before: Int?, limit: Int) async throws -> [Announcement] {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        return Array(
            items.filter {
                $0.id <= id && (before == nil || $0.id < before!) &&
                    $0.contentFormat == "markdown"
            }
            .sorted { $0.id > $1.id }
            .prefix(limit)
        )
    }

    func acknowledge(_ id: Int) async throws -> Int {
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        if id > cursor {
            acknowledged.append(id)
            cursor = id
        }
        return cursor
    }
}

@MainActor
struct AnnouncementCoordinatorTests {
    private func sample(_ id: Int, build: Int? = nil) -> Announcement {
        Announcement(
            id: id, title: "Announcement \(id)", summary: "Summary",
            contentFormat: "markdown", bodyMarkdown: "Content \(id)",
            expiresAt: nil, minimumIOSBuild: build
        )
    }

    private func newFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    @Test func offlineAcknowledgementAdvancesImmediatelyAndSyncsAfterRestart() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = AnnouncementLocalStore(directory: folder)
        let remote = AnnouncementRemoteStub()
        remote.items = [sample(1), sample(2)]
        remote.isOnline = false
        let cachedItems = remote.items
        try await store.update(userID: "user1") { $0.merge(cachedItems) }

        let coordinator = AnnouncementCoordinator(
            userID: "user1", installedBuild: 19, store: store,
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: false)
        #expect(coordinator.currentAnnouncement?.id == 1)
        #expect(coordinator.hasNext)

        await coordinator.acknowledgeCurrent()
        #expect(coordinator.currentAnnouncement?.id == 2)
        #expect(try await store.read(userID: "user1").pendingAcknowledgements == [1])

        let restored = AnnouncementCoordinator(
            userID: "user1", installedBuild: 19, store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        remote.isOnline = true
        await restored.start(sessionReady: true)
        #expect(remote.acknowledged == [1])
        #expect(restored.currentAnnouncement?.id == 2)
        #expect(try await store.read(userID: "user1").pendingAcknowledgements.isEmpty)
    }

    @Test func dismissingSheetLeavesAnnouncementUnreadForNextSession() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        let remote = AnnouncementRemoteStub()
        remote.isOnline = false
        let cachedItem = sample(4)
        try await store.update(userID: "user1") { $0.merge([cachedItem]) }

        let first = AnnouncementCoordinator(
            userID: "user1", installedBuild: 19, store: store, remote: remote, monitorNetwork: false
        )
        await first.start(sessionReady: false)
        first.dismiss()
        #expect(first.currentAnnouncement == nil)
        #expect(try await store.read(userID: "user1").acknowledgedThrough == 0)

        let second = AnnouncementCoordinator(
            userID: "user1", installedBuild: 19, store: store, remote: remote, monitorNetwork: false
        )
        await second.start(sessionReady: false)
        #expect(second.currentAnnouncement?.id == 4)
    }

    @Test func scanUsesFetchedIDAcrossPagesAndStopsAtIncompatibleBuild() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let remote = AnnouncementRemoteStub()
        remote.items = (1...25).map { sample($0, build: $0 == 23 ? 30 : nil) }
        let coordinator = AnnouncementCoordinator(
            userID: "pagination-user", installedBuild: 19,
            store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)

        #expect(remote.fetchedAfter == [0, 20])
        #expect(coordinator.currentAnnouncement?.id == 1)
        #expect(coordinator.hasNext)
        #expect(coordinator.canStartTutorials == false)
        #expect(try await AnnouncementLocalStore(directory: folder)
            .read(userID: "pagination-user").announcements.map(\.id) == Array(1...23))
    }

    @Test func regionsRefreshFindsNewAnnouncementsButForegroundDoesNot() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let remote = AnnouncementRemoteStub()
        remote.isOnline = false
        remote.items = [sample(1)]

        let coordinator = AnnouncementCoordinator(
            userID: "offline-user", installedBuild: 19,
            store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)
        #expect(coordinator.currentAnnouncement == nil)

        remote.isOnline = true
        await coordinator.retryPendingAcknowledgementsOnForeground()
        #expect(coordinator.currentAnnouncement == nil)
        #expect(remote.fetchedAfter.isEmpty)

        await coordinator.refreshOnRegionsPull()
        #expect(coordinator.currentAnnouncement?.id == 1)
        #expect(remote.fetchedAfter == [0])
    }

    @Test func sessionRecoveryDoesNotFetchNewAnnouncements() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let remote = AnnouncementRemoteStub()
        remote.items = [sample(1)]

        let coordinator = AnnouncementCoordinator(
            userID: "recovery-user", installedBuild: 19,
            store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: false)
        #expect(remote.fetchedAfter.isEmpty)

        await coordinator.updateSessionReady(true)
        #expect(remote.fetchedAfter.isEmpty)
        #expect(coordinator.currentAnnouncement == nil)

        await coordinator.refreshOnRegionsPull()
        #expect(remote.fetchedAfter == [0])
        #expect(coordinator.currentAnnouncement?.id == 1)
    }

    @Test func foregroundOnlyRetriesQueuedAcknowledgements() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        let remote = AnnouncementRemoteStub()
        remote.isOnline = false
        let saved = sample(1)
        try await store.update(userID: "sync-user") { state in
            state.merge([saved])
            state.recordAcknowledgement(1)
        }

        let coordinator = AnnouncementCoordinator(
            userID: "sync-user", installedBuild: 19,
            store: store, remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)
        #expect(try await store.read(userID: "sync-user").pendingAcknowledgements == [1])

        // Restored connectivity may upload a receipt, but must not check for
        // newly published announcements until Regions is refreshed.
        remote.isOnline = true
        await coordinator.retryPendingAcknowledgementsOnForeground()
        #expect(remote.acknowledged == [1])
        #expect(remote.fetchedAfter.isEmpty)
        #expect(try await store.read(userID: "sync-user").pendingAcknowledgements.isEmpty)
    }

    @Test func reattachingShellRestoresSessionWithoutExtraDiscovery() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let remote = AnnouncementRemoteStub()
        remote.items = [sample(1)]

        let coordinator = AnnouncementCoordinator(
            userID: "reattached-user", installedBuild: 19,
            store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)
        #expect(remote.fetchedAfter == [0])

        coordinator.stopMonitoring()
        await coordinator.start(sessionReady: true)
        #expect(remote.fetchedAfter == [0])

        await coordinator.refreshOnRegionsPull()
        #expect(remote.fetchedAfter == [0, 0])
    }

    @Test func queuedAcknowledgementsSynchroniseInOrder() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        try await store.update(userID: "ordered-user") { state in
            state.recordAcknowledgement(1)
            state.recordAcknowledgement(2)
            state.recordAcknowledgement(3)
        }
        let remote = AnnouncementRemoteStub()
        let coordinator = AnnouncementCoordinator(
            userID: "ordered-user", installedBuild: 19,
            store: store, remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)
        #expect(remote.acknowledged == [1, 2, 3])
        #expect(try await store.read(userID: "ordered-user").pendingAcknowledgements.isEmpty)
    }

    @Test func failedLocalWriteDoesNotAdvanceOrDismissTheAnnouncement() async throws {
        let folder = newFolder()
        let store = AnnouncementLocalStore(directory: folder)
        let remote = AnnouncementRemoteStub()
        remote.isOnline = false
        let cachedItem = sample(1)
        try await store.update(userID: "write-user") { $0.merge([cachedItem]) }

        let coordinator = AnnouncementCoordinator(
            userID: "write-user", installedBuild: 19,
            store: store, remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: false)
        #expect(coordinator.currentAnnouncement?.id == 1)

        // Make the cache location unwritable after the message has loaded.
        try FileManager.default.removeItem(at: folder)
        try Data("not a directory".utf8).write(to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }

        await coordinator.acknowledgeCurrent()
        #expect(coordinator.currentAnnouncement?.id == 1)
        #expect(coordinator.acknowledgementError != nil)
    }

    @Test func incompatibleFirstAnnouncementBlocksSubsequentNotices() async throws {
        let folder = newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let remote = AnnouncementRemoteStub()
        remote.items = [sample(1, build: 30), sample(2)]
        let coordinator = AnnouncementCoordinator(
            userID: "blocked-user", installedBuild: 19,
            store: AnnouncementLocalStore(directory: folder),
            remote: remote, monitorNetwork: false
        )
        await coordinator.start(sessionReady: true)
        #expect(coordinator.currentAnnouncement == nil)
        #expect(coordinator.canStartTutorials)
        #expect(remote.acknowledged.isEmpty)
    }
}
