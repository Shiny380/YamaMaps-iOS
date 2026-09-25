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
