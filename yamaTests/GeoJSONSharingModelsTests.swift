import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONSharingModelsTests {
    @Test func parsesEmbeddedMemberProfiles() throws {
        let data = Data("""
        {
          "owner": {
            "userId": "owner-1",
            "username": "dan",
            "displayName": "Daniel",
            "avatarPath": "owner-1/avatar.webp"
          },
          "members": [
            {
              "user": {
                "userId": "member-1",
                "username": "joey",
                "displayName": "Joey",
                "avatarPath": null
              },
              "permission": "editor",
              "restrictions": ["copy"],
              "grantedBy": "owner-1",
              "createdAt": "2026-09-24T00:00:00Z",
              "updatedAt": "2026-09-24T00:00:00Z"
            }
          ]
        }
        """.utf8)

        let response = try GeoJSONSharingModelParser.parseMembersResponse(data)

        #expect(response.owner.userID == "owner-1")
        #expect(response.owner.displayName == "Daniel")
        #expect(response.members.count == 1)
        #expect(response.members[0].permission == .editor)
        #expect(response.members[0].restrictions == [geoJSONDocumentRestrictionCopy])
        #expect(response.members[0].user.username == "joey")
    }

    @Test func parsesProfilelessMemberEmailFallback() throws {
        let data = Data("""
        {
          "owner": {
            "userId": "owner-1",
            "username": "dan",
            "displayName": "Daniel",
            "avatarPath": null,
            "email": null
          },
          "members": [
            {
              "user": {
                "userId": "member-1",
                "username": null,
                "displayName": null,
                "avatarPath": null,
                "email": "member@example.com"
              },
              "permission": "viewer",
              "grantedBy": "owner-1",
              "createdAt": "2026-09-24T00:00:00Z",
              "updatedAt": "2026-09-24T00:00:00Z"
            }
          ]
        }
        """.utf8)

        let response = try GeoJSONSharingModelParser.parseMembersResponse(data)

        #expect(response.members.count == 1)
        #expect(!response.members[0].user.hasProfile)
        #expect(response.members[0].user.email == "member@example.com")
        #expect(response.members[0].restrictions.isEmpty)
    }

    @Test func parsesSnakeCaseUserSearchProfiles() throws {
        let data = Data("""
        [
          {
            "id": "user-2",
            "username": "mountain_user",
            "display_name": "Mountain User",
            "avatar_path": "user-2/avatar.webp"
          }
        ]
        """.utf8)

        let results = try GeoJSONSharingModelParser.parseUserSearchResponse(data)

        #expect(results.count == 1)
        #expect(results[0].userID == "user-2")
        #expect(results[0].displayName == "Mountain User")
        #expect(results[0].avatarPath == "user-2/avatar.webp")
    }

    @Test func parsesEmailSearchResultWithoutProfile() throws {
        let data = Data("""
        [
          {
            "id": "user-without-profile",
            "username": null,
            "display_name": null,
            "avatar_path": null
          }
        ]
        """.utf8)

        let results = try GeoJSONSharingModelParser.parseUserSearchResponse(data)

        #expect(results.count == 1)
        #expect(results[0].userID == "user-without-profile")
        #expect(results[0].username == nil)
        #expect(results[0].displayName == nil)
        #expect(results[0].avatarPath == nil)
        #expect(!results[0].hasProfile)
    }

    @Test func parsesShareLinksWithNullExpiryAndToken() throws {
        let data = Data("""
        {
          "shareLinks": [
            {
              "id": "link-1",
              "name": "Family",
              "token": "listed-token",
              "permission": "viewer",
              "restrictions": ["copy"],
              "expiresAt": null,
              "createdBy": null,
              "createdAt": "2026-09-25T00:00:00Z"
            }
          ]
        }
        """.utf8)

        let links = try GeoJSONSharingModelParser.parseShareLinksResponse(data)

        #expect(links.count == 1)
        #expect(links[0].name == "Family")
        #expect(links[0].token == "listed-token")
        #expect(links[0].permission == .viewer)
        #expect(links[0].restrictions == [geoJSONDocumentRestrictionCopy])
        #expect(links[0].expiresAt == nil)
        #expect(links[0].createdBy == nil)
    }

    @Test func parsesSingleShareLinkToken() throws {
        let data = Data("""
        {
          "id": "link-1",
          "name": "Trip",
          "permission": "editor",
          "expiresAt": null,
          "createdBy": "user-1",
          "createdAt": "2026-09-25T00:00:00Z",
          "token": "abc123"
        }
        """.utf8)

        let link = try GeoJSONSharingModelParser.parseShareLinkResponse(data)

        #expect(link.name == "Trip")
        #expect(link.permission == .editor)
        #expect(link.token == "abc123")
        #expect(link.restrictions.isEmpty)
    }

    @Test func shareLinkListRequiresToken() {
        let data = Data("""
        {
          "shareLinks": [
            {
              "id": "link-1",
              "name": "Family",
              "permission": "viewer",
              "expiresAt": null,
              "createdBy": null,
              "createdAt": "2026-09-25T00:00:00Z"
            }
          ]
        }
        """.utf8)

        do {
            _ = try GeoJSONSharingModelParser.parseShareLinksResponse(data)
            Issue.record("Expected share-link parsing to fail without a token")
        } catch {
            // Expected: token is required for every listed share link.
        }
    }

    @Test func shareLinkRejectsManagerPermission() {
        #expect(throws: GeoJSONSharingValidationError.invalidShareLinkPermission) {
            _ = try GeoJSONDocumentShareLink(
                id: "link-1",
                name: "Family",
                token: "token",
                permission: .manager,
                expiresAt: nil,
                createdBy: nil,
                createdAt: "2026-09-25T00:00:00Z"
            )
        }
    }

    @Test func shareLinkRejectsInvalidName() {
        #expect(throws: GeoJSONSharingValidationError.invalidShareLinkName) {
            _ = try GeoJSONDocumentShareLink(
                id: "link-1",
                name: "   ",
                token: "token",
                permission: .viewer,
                expiresAt: nil,
                createdBy: nil,
                createdAt: "2026-09-25T00:00:00Z"
            )
        }
    }

    @Test func shareLinkRejectsNameLongerThan50Characters() {
        #expect(throws: GeoJSONSharingValidationError.invalidShareLinkName) {
            _ = try GeoJSONDocumentShareLink(
                id: "link-1",
                name: String(repeating: "a", count: 51),
                token: "token",
                permission: .viewer,
                expiresAt: nil,
                createdBy: nil,
                createdAt: "2026-09-25T00:00:00Z"
            )
        }
    }

    @Test func shareLinkRejectsBlankToken() {
        #expect(throws: GeoJSONSharingValidationError.missingShareLinkToken) {
            _ = try GeoJSONDocumentShareLink(
                id: "link-1",
                name: "Family",
                token: " ",
                permission: .viewer,
                expiresAt: nil,
                createdBy: nil,
                createdAt: "2026-09-25T00:00:00Z"
            )
        }
    }

    @Test func sharingEntitlementPolicyGatesOnlyFreeOwnerAtDirectMemberLimit() {
        #expect(!GeoJSONSharingEntitlementPolicy.requiresProToAddMember(
            isOwner: true,
            currentUserHasActivePro: false,
            directMemberCount: 0
        ))
        #expect(GeoJSONSharingEntitlementPolicy.requiresProToAddMember(
            isOwner: true,
            currentUserHasActivePro: false,
            directMemberCount: 1
        ))
        #expect(!GeoJSONSharingEntitlementPolicy.requiresProToAddMember(
            isOwner: true,
            currentUserHasActivePro: true,
            directMemberCount: 5
        ))
        #expect(!GeoJSONSharingEntitlementPolicy.requiresProToAddMember(
            isOwner: false,
            currentUserHasActivePro: false,
            directMemberCount: 5
        ))
    }

    @Test func sharingEntitlementPolicyGatesShareLinksOnlyForFreeOwner() {
        #expect(GeoJSONSharingEntitlementPolicy.requiresProForShareLinkMutation(
            isOwner: true,
            currentUserHasActivePro: false
        ))
        #expect(!GeoJSONSharingEntitlementPolicy.requiresProForShareLinkMutation(
            isOwner: true,
            currentUserHasActivePro: true
        ))
        #expect(!GeoJSONSharingEntitlementPolicy.requiresProForShareLinkMutation(
            isOwner: false,
            currentUserHasActivePro: false
        ))
    }

    @Test func sharingServerRestrictionReadsBackendCodesFrom403() {
        let proError = GeoJSONHTTPError.unexpectedResponse(
            statusCode: 403,
            responseBody: Data(#"{"code":"pro_required"}"#.utf8)
        )
        let memberError = GeoJSONHTTPError.unexpectedResponse(
            statusCode: 403,
            responseBody: Data(#"{"error":{"code":"member_limit_reached"}}"#.utf8)
        )
        let wrongStatus = GeoJSONHTTPError.unexpectedResponse(
            statusCode: 409,
            responseBody: Data(#"{"code":"pro_required"}"#.utf8)
        )

        #expect(geoJSONSharingServerRestriction(from: proError) == .proRequired)
        #expect(geoJSONSharingServerRestriction(from: memberError) == .memberLimitReached)
        #expect(geoJSONSharingServerRestriction(from: wrongStatus) == nil)
    }

    @Test func copyRestrictionDoesNotRemoveEditPermission() {
        let canvas = SavedCanvas(
            id: "doc-copy-restricted",
            userID: "me",
            regionID: "region-1",
            info: CanvasInfo(title: "Shared"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-copy-restricted",
                ownerUserID: "owner-1",
                permission: .editor,
                restrictions: [geoJSONDocumentRestrictionCopy]
            )
        )

        #expect(canvas.canEditCloudDocument)
        #expect(!canvas.canCopyOrExportCloudDocument)
    }

    @Test func linkOnlyEditorCannotManageSharingOrPublication() {
        let canvas = SavedCanvas(
            id: "doc-1",
            userID: "me",
            regionID: "region-1",
            info: CanvasInfo(title: "Shared"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-1",
                ownerUserID: "owner-1",
                permission: .editor,
                shareToken: "token"
            )
        )

        #expect(canvas.isLinkOnlyCloudAccess)
        #expect(canvas.canEditCloudDocument)
        #expect(!canvas.canManageCloudSharing)
        #expect(!canvas.canManageCloudPublication)
    }

    @Test func directManagerWithTokenRetainsManagementCapabilities() {
        let canvas = SavedCanvas(
            id: "doc-1",
            userID: "me",
            regionID: "region-1",
            info: CanvasInfo(title: "Shared"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-1",
                ownerUserID: "owner-1",
                permission: .manager,
                shareToken: "token",
                directPermission: .manager
            )
        )

        #expect(!canvas.isLinkOnlyCloudAccess)
        #expect(canvas.canManageCloudSharing)
        #expect(canvas.canManageCloudPublication)
    }

    @Test func ownershipFilterDistinguishesOwnedAndSharedRemotePlans() {
        let owned = GeoJSONPrivateDocumentListItem(
            documentID: "owned",
            ownerUserID: "me",
            name: "Owned",
            version: 1,
            permission: .manager,
            sizeBytes: 1
        )
        let shared = GeoJSONPrivateDocumentListItem(
            documentID: "shared",
            ownerUserID: "someone-else",
            name: "Shared",
            version: 1,
            permission: .viewer,
            sizeBytes: 1
        )

        #expect(!owned.isShared(with: "me"))
        #expect(shared.isShared(with: "me"))
        #expect(PlanOwnershipFilter.mine.includes(isShared: false))
        #expect(!PlanOwnershipFilter.mine.includes(isShared: true))
        #expect(PlanOwnershipFilter.shared.includes(isShared: true))
    }
}
