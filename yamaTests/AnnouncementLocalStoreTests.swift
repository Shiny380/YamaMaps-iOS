import Foundation
import Testing
@testable import yama

struct AnnouncementLocalStoreTests {
    private func announcement(_ id: Int) -> Announcement {
        Announcement(
            id: id, title: "Notice", summary: "Preview", contentFormat: "markdown",
            bodyMarkdown: "**Hello**", expiresAt: nil, minimumIOSBuild: nil,
            publishedAt: "2026-10-31T02:00:00Z"
        )
    }

    @Test func durableCacheSurvivesRecreationAndIsIsolatedByUser() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        let first = AnnouncementLocalStore(directory: folder)
        let savedAnnouncement = announcement(12)
        try await first.update(userID: "user-one") { state in
            state.merge([savedAnnouncement])
            state.recordAcknowledgement(12)
        }

        let reopened = AnnouncementLocalStore(directory: folder)
        let restored = try await reopened.read(userID: "user-one")
        #expect(restored.acknowledgedThrough == 12)
        #expect(restored.pendingAcknowledgements == [12])
        #expect(restored.announcements.map(\.id) == [12])
        #expect(restored.announcements.first?.publishedAt == "2026-10-31T02:00:00Z")
        #expect(try await reopened.read(userID: "user-two") == AnnouncementCacheState())

        try await reopened.update(userID: "user-one") { $0.confirmServerCursor(12) }
        #expect(try await first.read(userID: "user-one").pendingAcknowledgements.isEmpty)
    }

    @Test func legacyCacheWithoutRevisionIsStillDecodable() throws {
        let oldCache = Data("""
        {"acknowledgedThrough":2,"pendingAcknowledgements":[2],
         "announcements":[]}
        """.utf8)
        let state = try JSONDecoder().decode(AnnouncementCacheState.self, from: oldCache)
        #expect(state.acknowledgedThrough == 2)
        #expect(state.pendingAcknowledgements == [2])
        #expect(state.revision == nil)
    }

    @Test func concurrentUpdatesAreSerializedAndPersistRevision() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnnouncementLocalStore(directory: folder)
        let item = announcement(1)

        async let first: AnnouncementCacheState = store.update(userID: "same-user") {
            $0.recordAcknowledgement(1)
        }
        async let second: AnnouncementCacheState = store.update(userID: "same-user") {
            $0.merge([item])
        }
        _ = try await (first, second)

        let saved = try await store.read(userID: "same-user")
        #expect(saved.acknowledgedThrough == 1)
        #expect(saved.announcements.map(\.id) == [1])
        #expect(saved.revision == 2)
    }

    @Test func inaccessibleExistingStateNeverSilentlyResetsCursor() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = AnnouncementLocalStore(directory: folder)
        try await store.update(userID: "user-a") { $0.recordAcknowledgement(5) }
        let file = try #require(FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        try Data("{broken".utf8).write(to: file, options: .atomic)

        await #expect(throws: (any Error).self) {
            _ = try await store.read(userID: "user-a")
        }
    }
}
