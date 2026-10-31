import Foundation
import Supabase

protocol AnnouncementRemote {
    func readCursor() async throws -> Int
    func fetchAnnouncements(after id: Int, limit: Int) async throws -> [Announcement]
    func fetchHistory(through id: Int, before: Int?, limit: Int) async throws -> [Announcement]
    func acknowledge(_ id: Int) async throws -> Int
}

private struct AnnouncementCursorRow: Decodable {
    let lastReadAnnouncementID: Int

    enum CodingKeys: String, CodingKey {
        case lastReadAnnouncementID = "last_read_announcement_id"
    }
}

private struct AnnouncementAcknowledgement: Encodable, Sendable {
    let announcementID: Int

    enum CodingKeys: String, CodingKey {
        case announcementID = "p_announcement_id"
    }
}

/// Uses the existing Supabase session, token refresh and publishable key.
enum AnnouncementAPIError: Error {
    case wrongAccount
}

struct SupabaseAnnouncementRemote: AnnouncementRemote {
    private let userID: String
    private let clientProvider: SupabaseClientProvider

    init(userID: String, clientProvider: SupabaseClientProvider = .shared) {
        self.userID = userID
        self.clientProvider = clientProvider
    }

    private func authenticatedClient() throws -> SupabaseClient {
        let client = try clientProvider.requireClient()
        guard client.auth.currentUser?.id.uuidString.lowercased() == userID.lowercased() else {
            throw AnnouncementAPIError.wrongAccount
        }
        return client
    }

    func readCursor() async throws -> Int {
        let client = try authenticatedClient()
        let rows: [AnnouncementCursorRow] = try await client
            .from("user_state")
            .select("last_read_announcement_id")
            .limit(1)
            .execute()
            .value
        return rows.first?.lastReadAnnouncementID ?? 0
    }

    func fetchAnnouncements(after id: Int, limit: Int = 20) async throws -> [Announcement] {
        let client = try authenticatedClient()
        return try await client
            .from("announcements")
            .select("id,title,summary,content_format,body_markdown,published_at,expires_at,min_ios_build")
            .gt("id", value: id)
            .order("id", ascending: true)
            .limit(limit)
            .execute()
            .value
    }

    func fetchHistory(through id: Int, before: Int? = nil, limit: Int = 20) async throws -> [Announcement] {
        let client = try authenticatedClient()
        var query = client
            .from("announcements")
            .select("id,title,summary,content_format,body_markdown,published_at,expires_at,min_ios_build")
            .lte("id", value: id)
            .eq("content_format", value: "markdown")
        if let before {
            query = query.lt("id", value: before)
        }
        return try await query
            .order("id", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func acknowledge(_ id: Int) async throws -> Int {
        let client = try authenticatedClient()
        let cursor: Int = try await client
            .rpc("mark_announcement_read", params: AnnouncementAcknowledgement(announcementID: id))
            .execute()
            .value
        return cursor
    }
}
