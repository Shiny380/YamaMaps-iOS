import Foundation

let geoJSONDocumentRestrictionCopy = "copy"

enum GeoJSONSharingProFeature: Equatable, Sendable {
    case directSharing
    case shareLinks
}

enum GeoJSONSharingServerRestriction: Equatable, Sendable {
    case proRequired
    case memberLimitReached
}

enum GeoJSONSharingEntitlementPolicy {
    static let freeDirectMemberLimit = 1

    static func requiresProToAddMember(
        isOwner: Bool,
        currentUserHasActivePro: Bool,
        directMemberCount: Int
    ) -> Bool {
        isOwner && !currentUserHasActivePro && directMemberCount >= freeDirectMemberLimit
    }

    static func requiresProForShareLinkMutation(
        isOwner: Bool,
        currentUserHasActivePro: Bool
    ) -> Bool {
        isOwner && !currentUserHasActivePro
    }
}

func geoJSONSharingServerRestriction(from error: Error) -> GeoJSONSharingServerRestriction? {
    guard let httpError = error as? GeoJSONHTTPError else {
        return nil
    }

    let statusCode: Int
    let responseBody: Data
    switch httpError {
    case let .unexpectedResponse(code, body):
        statusCode = code
        responseBody = body
    default:
        return nil
    }

    guard statusCode == 403,
          let object = try? JSONSerialization.jsonObject(with: responseBody),
          let json = object as? [String: Any] else {
        return nil
    }

    let code = (json["code"] as? String)
        ?? ((json["error"] as? [String: Any])?["code"] as? String)
    switch code {
    case "pro_required":
        return .proRequired
    case "member_limit_reached":
        return .memberLimitReached
    default:
        return nil
    }
}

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

struct GeoJSONDocumentMemberUser: Codable, Equatable, Sendable {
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

    private enum CodingKeys: String, CodingKey {
        case userID = "userId"
        case username
        case displayName
        case avatarPath
        case email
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
    let restrictions: Set<String>
    let grantedBy: String?
    let createdAt: String
    let updatedAt: String

    init(
        user: GeoJSONDocumentMemberUser,
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String> = [],
        grantedBy: String?,
        createdAt: String,
        updatedAt: String
    ) {
        self.user = user
        self.permission = permission
        self.restrictions = restrictions
        self.grantedBy = grantedBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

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

struct GeoJSONDocumentShareLink: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let token: String
    let permission: GeoJSONDocumentPermission
    let restrictions: Set<String>
    let expiresAt: String?
    let createdBy: String?
    let createdAt: String

    init(
        id: String,
        name: String,
        token: String,
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String> = [],
        expiresAt: String?,
        createdBy: String?,
        createdAt: String
    ) throws {
        guard permission == .viewer || permission == .editor else {
            throw GeoJSONSharingValidationError.invalidShareLinkPermission
        }
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty, normalizedName.count <= 50 else {
            throw GeoJSONSharingValidationError.invalidShareLinkName
        }
        let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedToken.isEmpty else {
            throw GeoJSONSharingValidationError.missingShareLinkToken
        }
        self.id = id
        self.name = normalizedName
        self.token = normalizedToken
        self.permission = permission
        self.restrictions = restrictions
        self.expiresAt = expiresAt
        self.createdBy = createdBy
        self.createdAt = createdAt
    }
}

enum GeoJSONSharingValidationError: Error, Equatable {
    case invalidShareLinkPermission
    case invalidShareLinkName
    case missingShareLinkToken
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
            owner: try documentUser(ownerObject),
            members: try memberObjects.map { object in
                guard let user = object["user"] as? [String: Any],
                      let permissionRaw = object["permission"] as? String,
                      let permission = GeoJSONDocumentPermission(rawValue: permissionRaw),
                      let createdAt = object["createdAt"] as? String,
                      let updatedAt = object["updatedAt"] as? String else {
                    throw GeoJSONSharingParsingError.invalidResponse("document member")
                }
                return GeoJSONDocumentMember(
                    user: try documentUser(user),
                    permission: permission,
                    restrictions: stringSet("restrictions", in: object),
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

    static func parseShareLinksResponse(_ data: Data) throws -> [GeoJSONDocumentShareLink] {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let json = object as? [String: Any],
              let rows = json["shareLinks"] as? [[String: Any]] else {
            throw GeoJSONSharingParsingError.invalidResponse("document share links")
        }
        return try rows.map { try shareLink($0) }
    }

    static func parseShareLinkResponse(_ data: Data) throws -> GeoJSONDocumentShareLink {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let row = object as? [String: Any] else {
            throw GeoJSONSharingParsingError.invalidResponse("document share link")
        }
        return try shareLink(row)
    }

    private static func shareLink(_ row: [String: Any]) throws -> GeoJSONDocumentShareLink {
        guard let id = row["id"] as? String,
              let name = row["name"] as? String,
              let token = row["token"] as? String,
              let permissionRaw = row["permission"] as? String,
              let permission = GeoJSONDocumentPermission(rawValue: permissionRaw),
              let createdAt = row["createdAt"] as? String else {
            throw GeoJSONSharingParsingError.invalidResponse("document share link")
        }
        return try GeoJSONDocumentShareLink(
            id: id,
            name: name,
            token: token,
            permission: permission,
            restrictions: stringSet("restrictions", in: row),
            expiresAt: optionalString("expiresAt", in: row),
            createdBy: optionalString("createdBy", in: row),
            createdAt: createdAt
        )
    }

    static func documentUser(_ object: [String: Any]) throws -> GeoJSONDocumentMemberUser {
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

    private static func stringSet(_ key: String, in object: [String: Any]) -> Set<String> {
        let values = object[key] as? [String] ?? []
        return Set(values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        })
    }
}

extension GeoJSONPrivateDocumentListItem {
    var canCopyOrExport: Bool {
        !restrictions.contains(geoJSONDocumentRestrictionCopy)
    }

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

    var canCopyOrExportCloudDocument: Bool {
        !cloud.restrictions.contains(geoJSONDocumentRestrictionCopy)
    }

    var isLinkOnlyCloudAccess: Bool {
        cloud.cloudDocumentID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            cloud.shareToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            cloud.directPermission == nil
    }

    var hasDirectCloudAccess: Bool {
        !isLinkOnlyCloudAccess
    }

    var canManageCloudSharing: Bool {
        if isLinkOnlyCloudAccess {
            return false
        }
        if cloud.shareToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return cloud.directPermission?.canManageSharing == true
        }
        return !isSharedPlan || effectiveCloudPermission.canManageSharing
    }

    var canManageCloudPublication: Bool {
        if isLinkOnlyCloudAccess {
            return false
        }
        if cloud.shareToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return cloud.directPermission?.canManagePublication == true
        }
        return !isSharedPlan || effectiveCloudPermission.canManagePublication
    }
}

extension GeoJSONDocumentPermission {
    var accessRank: Int {
        switch self {
        case .viewer: 1
        case .editor: 2
        case .manager: 3
        }
    }
}
