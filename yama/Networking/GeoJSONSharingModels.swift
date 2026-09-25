import Foundation

enum GeoJSONDocumentPermission: String, CaseIterable, Codable, Sendable, Hashable {
    case viewer
    case editor
    case manager

    var label: String {
        switch self {
        case .viewer: "Viewer"
        case .editor: "Editor"
        case .manager: "Manager"
        }
    }

    var canEditDocument: Bool { self != .viewer }
    var canManageSharing: Bool { self == .manager }
    var canManagePublication: Bool { self == .manager }
}

struct GeoJSONDocumentMemberUser: Equatable, Sendable {
    let userID: String
    let username: String?
    let displayName: String?
    let avatarPath: String?
    let email: String?

    init(
        userID: String,
        username: String?,
        displayName: String?,
        avatarPath: String?,
        email: String? = nil
    ) {
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.avatarPath = avatarPath
        self.email = email
    }

    var hasProfile: Bool { username != nil }

    var publishedAuthor: GeoJSONPublishedAuthor {
        GeoJSONPublishedAuthor(
            userID: userID,
            username: username,
            displayName: displayName,
            avatarPath: avatarPath
        )
    }
}

struct GeoJSONDocumentMember: Equatable, Sendable, Identifiable {
    let user: GeoJSONDocumentMemberUser
    let permission: GeoJSONDocumentPermission
    let grantedBy: String?
    let createdAt: String
    let updatedAt: String

    var id: String { user.userID }
}

struct GeoJSONDocumentMembersResponse: Equatable, Sendable {
    let owner: GeoJSONDocumentMemberUser
    let members: [GeoJSONDocumentMember]
}

struct GeoJSONUserSearchResult: Equatable, Sendable, Identifiable {
    let userID: String
    let username: String?
    let displayName: String?
    let avatarPath: String?

    var hasProfile: Bool { username != nil }

    var id: String { userID }

    var memberUser: GeoJSONDocumentMemberUser {
        GeoJSONDocumentMemberUser(
            userID: userID,
            username: username,
            displayName: displayName,
            avatarPath: avatarPath,
            email: nil
        )
    }
}

private enum GeoJSONSharingParsingError: Error {
    case invalidResponse(String)
}

enum GeoJSONSharingModelParser {
    static func parseMembersResponse(_ data: Data) throws -> GeoJSONDocumentMembersResponse {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let json = object as? [String: Any],
              let ownerObject = json["owner"] as? [String: Any],
              let memberObjects = json["members"] as? [[String: Any]] else {
            throw GeoJSONSharingParsingError.invalidResponse("document members")
        }

        return GeoJSONDocumentMembersResponse(
            owner: try memberUser(ownerObject),
            members: try memberObjects.map { object in
                guard let user = object["user"] as? [String: Any],
                      let permissionRaw = object["permission"] as? String,
                      let permission = GeoJSONDocumentPermission(rawValue: permissionRaw),
                      let createdAt = object["createdAt"] as? String,
                      let updatedAt = object["updatedAt"] as? String else {
                    throw GeoJSONSharingParsingError.invalidResponse("document member")
                }
                return GeoJSONDocumentMember(
                    user: try memberUser(user),
                    permission: permission,
                    grantedBy: optionalString("grantedBy", in: object),
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
            }
        )
    }

    static func parseUserSearchResponse(_ data: Data) throws -> [GeoJSONUserSearchResult] {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let rows = object as? [[String: Any]] else {
            throw GeoJSONSharingParsingError.invalidResponse("user search")
        }
        return try rows.map { row in
            guard let id = row["id"] as? String else {
                throw GeoJSONSharingParsingError.invalidResponse("user search result")
            }
            return GeoJSONUserSearchResult(
                userID: id,
                username: optionalString("username", in: row),
                displayName: optionalString("display_name", in: row),
                avatarPath: optionalString("avatar_path", in: row)
            )
        }
    }

    private static func memberUser(_ object: [String: Any]) throws -> GeoJSONDocumentMemberUser {
        guard let userID = object["userId"] as? String else {
            throw GeoJSONSharingParsingError.invalidResponse("document member user")
        }
        return GeoJSONDocumentMemberUser(
            userID: userID,
            username: optionalString("username", in: object),
            displayName: optionalString("displayName", in: object),
            avatarPath: optionalString("avatarPath", in: object),
            email: optionalString("email", in: object)
        )
    }

    private static func optionalString(_ key: String, in object: [String: Any]) -> String? {
        guard let value = object[key] as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension GeoJSONPrivateDocumentListItem {
    func isShared(with userID: String?) -> Bool {
        guard let userID, !userID.isEmpty, !ownerUserID.isEmpty else { return false }
        return ownerUserID != userID
    }
}

extension SavedCanvas {
    var isSharedPlan: Bool {
        guard let ownerUserID = cloud.ownerUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !ownerUserID.isEmpty else {
            return false
        }
        return ownerUserID != userID
    }

    var effectiveCloudPermission: GeoJSONDocumentPermission {
        cloud.permission ?? .manager
    }

    var canEditCloudDocument: Bool {
        !isSharedPlan || effectiveCloudPermission.canEditDocument
    }

    var canManageCloudSharing: Bool {
        !isSharedPlan || effectiveCloudPermission.canManageSharing
    }

    var canManageCloudPublication: Bool {
        !isSharedPlan || effectiveCloudPermission.canManagePublication
    }
}
