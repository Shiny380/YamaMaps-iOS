import Foundation
import Supabase

protocol AnnouncementRemote {
    func readCursor() async throws -> Int
    func fetchAnnouncements(after id: Int, limit: Int) async throws -> [Announcement]
    func acknowledge(_ id: Int) async throws -> Int
}

private struct AnnouncementCursorRow: Decodable {
    let lastReadAnnouncementID: Int

    enum CodingKeys: String, CodingKey {
        case lastReadAnnouncementID = "last_read_announcement_id"
    }
}

private struct AnnouncementAcknowledgement: Encodable {
    let announcementID: Int

    enum CodingKeys: String, CodingKey {
        case announcementID = "p_announcement_id"
    }
}

/// Uses the existing Supabase session, token refresh and publishable key.
struct SupabaseAnnouncementRemote: AnnouncementRemote {
    private let clientProvider: SupabaseClientProvider

    init(clientProvider: SupabaseClientProvider = .shared) {
        self.clientProvider = clientProvider
    }

    func readCursor() async throws -> Int {
        let client = try clientProvider.requireClient()
        let rows: [AnnouncementCursorRow] = try await client
            .from("user_state")
            .select("last_read_announcement_id")
            .limit(1)
            .execute()
            .value
        return rows.first?.lastReadAnnouncementID ?? 0
    }

    func fetchAnnouncements(after id: Int, limit: Int = 20) async throws -> [Announcement] {
        let client = try clientProvider.requireClient()
        return try await client
            .from("announcements")
            .select("id,title,summary,content_format,body_markdown,expires_at,min_ios_build")
            .gt("id", value: id)
            .order("id", ascending: true)
            .limit(limit)
            .execute()
            .value
    }

    func acknowledge(_ id: Int) async throws -> Int {
        let client = try clientProvider.requireClient()
        let cursor: Int = try await client
            .rpc("mark_announcement_read", params: AnnouncementAcknowledgement(announcementID: id))
            .execute()
            .value
        return cursor
    }
}
