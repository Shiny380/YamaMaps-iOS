import Foundation

/// Immutable announcement data is independent of the main actor so the local store
/// can encode/decode it safely on its own actor. IDs are ordered read cursors.
nonisolated struct Announcement: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let summary: String
    let contentFormat: String
    let bodyMarkdown: String?
    let expiresAt: String?
    let minimumIOSBuild: Int?
    /// Optional to decode snapshots saved before publication dates were fetched.
    var publishedAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, summary
        case contentFormat = "content_format"
        case bodyMarkdown = "body_markdown"
        case expiresAt = "expires_at"
        case minimumIOSBuild = "min_ios_build"
        case publishedAt = "published_at"
    }

    var publishedDate: Date? {
        guard let publishedAt else { return nil }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = parser.date(from: publishedAt) { return date }
        parser.formatOptions = [.withInternetDateTime]
        return parser.date(from: publishedAt)
    }

    var publicationDateLabel: String? {
        publishedDate?.formatted(date: .abbreviated, time: .omitted)
    }

    func isExpired(at date: Date) -> Bool {
        guard let expiresAt else { return false }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expiry = parser.date(from: expiresAt) ?? {
            parser.formatOptions = [.withInternetDateTime]
            return parser.date(from: expiresAt)
        }()
        return expiry.map { $0 <= date } ?? false
    }

    var isSupportedMarkdown: Bool {
        contentFormat == "markdown" && bodyMarkdown?.isEmpty == false
    }
}

/// Persistent, Sendable cache snapshot used by the background storage actor.
/// Explicitly opt out of the project's default MainActor isolation.
nonisolated struct AnnouncementCacheState: Codable, Equatable, Sendable {
    var acknowledgedThrough = 0
    var pendingAcknowledgements: [Int] = []
    var announcements: [Announcement] = []
    /// Monotonic local revision prevents out-of-order asynchronous UI snapshots.
    /// Optional so existing cache JSON remains decodable.
    var revision: Int? = nil

    mutating func recordAcknowledgement(_ id: Int) {
        guard id > acknowledgedThrough else { return }
        acknowledgedThrough = id
        pendingAcknowledgements = Array(Set(pendingAcknowledgements + [id])).sorted()
    }

    mutating func confirmServerCursor(_ serverCursor: Int) {
        acknowledgedThrough = max(acknowledgedThrough, serverCursor)
        pendingAcknowledgements.removeAll { $0 <= serverCursor }
    }

    mutating func merge(_ fetched: [Announcement]) {
        var byID = Dictionary(uniqueKeysWithValues: announcements.map { ($0.id, $0) })
        for item in fetched { byID[item.id] = item }
        announcements = byID.values.sorted { $0.id < $1.id }
    }

    /// After a successful complete server scan, forget unpublished/inactive
    /// unread rows that were previously cached. Never remove acknowledged
    /// history, including receipts committed during the network request.
    mutating func reconcileUnread(after scanStartID: Int, with fetched: [Announcement]) {
        let protectedThrough = max(scanStartID, acknowledgedThrough)
        announcements.removeAll { $0.id > protectedThrough }
        merge(fetched)
    }
}

/// Actor operations may resume on MainActor in a different order from their
/// durable writes. Accept only snapshots at least as recent as the current UI.
nonisolated func shouldAcceptCacheSnapshot(
    current: AnnouncementCacheState,
    incoming: AnnouncementCacheState
) -> Bool {
    (incoming.revision ?? 0) >= (current.revision ?? 0)
}

/// Stop at the first incompatible or as-yet-unsupported entry. Expired rows can
/// be skipped; the server RPC also skips those gaps when acknowledging.
nonisolated func pendingMarkdownAnnouncements(
    state: AnnouncementCacheState,
    installedBuild: Int,
    now: Date = Date()
) -> [Announcement] {
    var pending: [Announcement] = []
    for item in state.announcements.sorted(by: { $0.id < $1.id }) {
        if item.id <= state.acknowledgedThrough || item.isExpired(at: now) { continue }
        if (item.minimumIOSBuild ?? 0) > installedBuild || !item.isSupportedMarkdown { break }
        pending.append(item)
    }
    return pending
}
