import Foundation
import Testing
@testable import yama

struct AnnouncementModelsTests {
    private let now = Date(timeIntervalSince1970: 1_793_404_800) // 2026-10-31 UTC

    private func make(
        _ id: Int,
        format: String = "markdown",
        minimumBuild: Int? = nil,
        expiry: String? = nil
    ) -> Announcement {
        Announcement(
            id: id,
            title: "Announcement \(id)",
            summary: "Summary \(id)",
            contentFormat: format,
            bodyMarkdown: format == "markdown" ? "Content \(id)" : nil,
            expiresAt: expiry,
            minimumIOSBuild: minimumBuild
        )
    }

    @Test func orderedQueueSkipsExpiredAndStopsAtIncompatibleBuild() {
        let state = AnnouncementCacheState(
            announcements: [
                make(1, expiry: "2026-10-30T00:00:00Z"),
                make(2),
                make(3, minimumBuild: 25),
                make(4)
            ]
        )
        #expect(pendingMarkdownAnnouncements(state: state, installedBuild: 19, now: now).map(\.id) == [2])
    }

    @Test func htmlBlocksSubsequentItemsUntilSliceThree() {
        let state = AnnouncementCacheState(announcements: [
            make(1), make(2, format: "html"), make(3)
        ])
        #expect(pendingMarkdownAnnouncements(state: state, installedBuild: 19, now: now).map(\.id) == [1])
    }

    @Test func localAcknowledgementIsMonotonicAndPendingUntilConfirmed() {
        var state = AnnouncementCacheState(announcements: [make(1), make(2)])
        state.recordAcknowledgement(1)
        state.recordAcknowledgement(2)
        state.recordAcknowledgement(2)
        #expect(state.acknowledgedThrough == 2)
        #expect(state.pendingAcknowledgements == [1, 2])

        state.confirmServerCursor(1)
        #expect(state.pendingAcknowledgements == [2])
        #expect(state.acknowledgedThrough == 2)
        state.confirmServerCursor(2)
        #expect(state.pendingAcknowledgements.isEmpty)
        state.confirmServerCursor(1)
        #expect(state.acknowledgedThrough == 2)
    }

    @Test func fetchedPagesMergeWithoutDuplicatingOrLosingCachedItems() {
        var state = AnnouncementCacheState(announcements: [make(3), make(1)])
        state.merge([make(2), make(3)])
        #expect(state.announcements.map(\.id) == [1, 2, 3])
    }

    @Test func expiryBoundaryAndFractionalTimestamp() {
        #expect(make(1, expiry: "2026-10-30T00:00:00.000Z").isExpired(at: now))
        #expect(!make(2, expiry: "2026-11-01T00:00:00Z").isExpired(at: now))
        #expect(!make(3).isExpired(at: now))
    }

    @Test func missingPublishedAtRemainsCompatibleWithOlderJSON() throws {
        let legacy = Data("""
        {"id":5,"title":"Older record","summary":"Existing cache",
         "content_format":"markdown","body_markdown":"Hello",
         "expires_at":null,"min_ios_build":null}
        """.utf8)
        let item = try JSONDecoder().decode(Announcement.self, from: legacy)
        #expect(item.publishedAt == nil)
        #expect(item.publicationDateLabel == nil)
    }

    @Test func authoritativeScanRemovesStaleUnreadWithoutDiscardingAcknowledgedHistory() {
        var state = AnnouncementCacheState(
            acknowledgedThrough: 1,
            pendingAcknowledgements: [1],
            announcements: [make(1), make(2, format: "html"), make(3)]
        )
        state.reconcileUnread(after: 1, with: [make(3)])
        #expect(state.announcements.map(\\.id) == [1, 3])
        #expect(state.pendingAcknowledgements == [1])
        #expect(state.acknowledgedThrough == 1)
    }

    @Test func staleStoreSnapshotsCannotRegressAnnouncementUIState() {
        var current = AnnouncementCacheState()
        current.revision = 3
        current.recordAcknowledgement(2)
        var stale = AnnouncementCacheState()
        stale.revision = 2
        stale.recordAcknowledgement(1)
        #expect(!shouldAcceptCacheSnapshot(current: current, incoming: stale))
        stale.revision = 4
        #expect(shouldAcceptCacheSnapshot(current: current, incoming: stale))
    }

    @Test func postgrestPayloadDecodesSnakeCase() throws {
        let response = Data("""
        {"id":12,"title":"Japan terrain","summary":"Terrain updated",
         "content_format":"markdown","body_markdown":"![Map](https://example.com/map.png)",
         "published_at":"2026-10-31T02:00:00.123Z",
         "expires_at":null,"min_ios_build":19}
        """.utf8)
        let decoded = try JSONDecoder().decode(Announcement.self, from: response)
        #expect(decoded.id == 12)
        #expect(decoded.minimumIOSBuild == 19)
        #expect(decoded.isSupportedMarkdown)
        #expect(decoded.publishedAt == "2026-10-31T02:00:00.123Z")
        #expect(decoded.publishedDate != nil)
        #expect(decoded.publicationDateLabel?.isEmpty == false)
    }
}
