import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONCloudAPITests {

    @Test func listPrivateDocumentsUsesGetAndParsesResponse() async throws {
        let transport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"documents\":[]}".utf8)))
        let api = makeAPI(transport: transport)

        let response = try await api.listPrivateDocuments()

        #expect(response.documents.isEmpty)
        #expect(transport.requests == [
            HTTPRequest(
                url: URL(string: "https://example.com/v1/be/geojson/list")!,
                cachePolicy: .reloadIgnoringLocalCacheData,
                headers: ["Cache-Control": "no-cache, no-store, max-age=0", "Pragma": "no-cache"]
            )
        ])
    }

    @Test func privateDetailAndDownloadUseExpectedRoutes() async throws {
        let detailTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("""
        {
          "documentId": "doc-1",
          "owner": {
            "userId": "user-1",
            "username": "owner",
            "displayName": "Owner",
            "avatarPath": null
          },
          "name": "Map One",
          "version": 1,
          "permission": "manager",
          "sizeBytes": 5,
          "createdAt": "2026-06-15T00:00:00Z",
          "updatedAt": "2026-06-16T00:00:00Z",
          "geojson": {"type":"FeatureCollection","features":[]}
        }
        """.utf8)))
        let downloadTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("raw-geojson".utf8)))
        let detailAPI = makeAPI(transport: detailTransport)
        let downloadAPI = makeAPI(transport: downloadTransport)

        let detail = try await detailAPI.getPrivateDocumentDetail(documentID: "doc-1")
        let download = try await downloadAPI.downloadPrivateDocumentGeoJSON(documentID: "doc-1")

        #expect(detail.documentID == "doc-1")
        #expect(download == "raw-geojson")
        #expect(detailTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1")
        #expect(downloadTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1/geojson")
    }

    @Test func createUpdateDeleteUseExpectedMethodsAndContentTypes() async throws {
        let createTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"documentId\":\"doc-1\",\"version\":0,\"created\":true}".utf8)))
        let updateTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"documentId\":\"doc-1\",\"version\":1,\"created\":false}".utf8)))
        let deleteTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 204, headers: [:], body: Data()))

        let createAPI = makeAPI(transport: createTransport)
        let updateAPI = makeAPI(transport: updateTransport)
        let deleteAPI = makeAPI(transport: deleteTransport)

        _ = try await createAPI.createPrivateDocument(geoJSON: "{\"type\":\"FeatureCollection\",\"features\":[]}")
        _ = try await updateAPI.updatePrivateDocument(documentID: "doc-1", geoJSON: "{}")
        try await deleteAPI.deletePrivateDocument(documentID: "doc-1")

        #expect(createTransport.requests[0].method == .post)
        #expect(createTransport.requests[0].headers["Content-Type"] == GeoJSONHTTPTransport.geoJSONContentType)
        #expect(updateTransport.requests[0].method == .put)
        #expect(updateTransport.requests[0].headers["Content-Type"] == GeoJSONHTTPTransport.geoJSONContentType)
        #expect(deleteTransport.requests[0].method == .delete)
    }

    @Test func shareTokenIsAttachedOnlyToTokenAwareDocumentCalls() async throws {
        let detailTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("""
        {
          "documentId": "doc-1",
          "owner": {
            "userId": "owner-1",
            "username": "owner",
            "displayName": "Plan Owner",
            "avatarPath": null
          },
          "name": "Shared",
          "version": 3,
          "permission": "editor",
          "sizeBytes": 100,
          "createdAt": "2026-09-24T00:00:00Z",
          "updatedAt": "2026-09-25T00:00:00Z",
          "geojson": {"type":"FeatureCollection","metadata":{"canvasName":"Shared"},"features":[]}
        }
        """.utf8)))
        let downloadTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8)))
        let updateTransport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {"documentId":"doc-1","version":4,"created":false}
            """.utf8)
        ))

        _ = try await makeAPI(transport: detailTransport)
            .getPrivateDocumentDetail(documentID: "doc-1", shareToken: "token-1")
        _ = try await makeAPI(transport: downloadTransport)
            .downloadPrivateDocumentGeoJSON(documentID: "doc-1", shareToken: "token-2")
        _ = try await makeAPI(transport: updateTransport)
            .updatePrivateDocument(
                documentID: "doc-1",
                geoJSON: "{}",
                expectedVersion: 3,
                shareToken: "token-3"
            )

        #expect(detailTransport.requests[0].headers["X-GeoJSON-Share-Token"] == "token-1")
        #expect(downloadTransport.requests[0].headers["X-GeoJSON-Share-Token"] == "token-2")
        #expect(updateTransport.requests[0].headers["X-GeoJSON-Share-Token"] == "token-3")
        #expect(updateTransport.requests[0].headers["If-Match"] == "\"3\"")

        let directTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("""
        {
          "documentId": "doc-1",
          "owner": {
            "userId": "owner-1",
            "username": "owner",
            "displayName": "Plan Owner",
            "avatarPath": null
          },
          "name": "Shared",
          "version": 3,
          "permission": "viewer",
          "sizeBytes": 100,
          "createdAt": "2026-09-24T00:00:00Z",
          "updatedAt": "2026-09-25T00:00:00Z",
          "geojson": {"type":"FeatureCollection","metadata":{"canvasName":"Shared"},"features":[]}
        }
        """.utf8)))
        _ = try await makeAPI(transport: directTransport).getPrivateDocumentDetail(documentID: "doc-1")
        #expect(directTransport.requests[0].headers["X-GeoJSON-Share-Token"] == nil)
    }

    @Test func shareLinkManagementUsesExpectedRoutesMethodsAndBody() async throws {
        let listTransport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "shareLinks":[
                {
                  "id":"link-listed",
                  "name":"Listed link",
                  "token":"token-listed",
                  "permission":"viewer",
                  "restrictions":["copy"],
                  "expiresAt":null,
                  "createdBy":"user-1",
                  "createdAt":"2026-09-25T00:00:00Z"
                }
              ]
            }
            """.utf8)
        ))
        let createTransport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 201,
            headers: [:],
            body: Data("""
            {
              "id":"link-1",
              "name":"Created link",
              "permission":"editor",
              "restrictions":["copy"],
              "expiresAt":null,
              "createdBy":"user-1",
              "createdAt":"2026-09-25T00:00:00Z",
              "token":"token-created"
            }
            """.utf8)
        ))
        let patchShareLinkTransport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id":"link-1",
              "name":"Family",
              "permission":"editor",
              "restrictions":[],
              "expiresAt":null,
              "createdBy":"user-1",
              "createdAt":"2026-09-25T00:00:00Z",
              "token":"token-created"
            }
            """.utf8)
        ))
        let revokeTransport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 204,
            headers: [:],
            body: Data()
        ))

        let listed = try await makeAPI(transport: listTransport).listDocumentShareLinks(documentID: "doc-1")
        let created = try await makeAPI(transport: createTransport).createDocumentShareLink(
            documentID: "doc-1",
            name: "  Created link  ",
            permission: .editor,
            expiresAt: nil,
            restrictions: [geoJSONDocumentRestrictionCopy]
        )
        let patched = try await makeAPI(transport: patchShareLinkTransport).patchDocumentShareLink(
            documentID: "doc-1",
            linkID: "link-1",
            name: "Family",
            expiresAt: nil,
            restrictions: []
        )
        try await makeAPI(transport: revokeTransport).revokeDocumentShareLink(
            documentID: "doc-1",
            linkID: "link-1"
        )

        #expect(listTransport.requests[0].method == .get)
        #expect(listTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links")
        #expect(listed.count == 1)
        #expect(listed[0].name == "Listed link")
        #expect(listed[0].token == "token-listed")
        #expect(listed[0].restrictions == [geoJSONDocumentRestrictionCopy])
        #expect(createTransport.requests[0].method == .post)
        #expect(createTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links")
        let createBody = try #require(createTransport.requests[0].body)
        let createJSON = try #require(JSONSerialization.jsonObject(with: createBody) as? [String: Any])
        #expect(createJSON["name"] as? String == "Created link")
        #expect(createJSON["permission"] as? String == "editor")
        #expect(createJSON["restrictions"] as? [String] == ["copy"])
        #expect(createJSON["expiresAt"] is NSNull)
        #expect(created.name == "Created link")
        #expect(created.token == "token-created")
        #expect(created.restrictions == [geoJSONDocumentRestrictionCopy])

        #expect(patchShareLinkTransport.requests[0].method == .patch)
        #expect(patchShareLinkTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links/link-1")
        let patchBody = try #require(patchShareLinkTransport.requests[0].body)
        let patchJSON = try #require(JSONSerialization.jsonObject(with: patchBody) as? [String: Any])
        #expect(patchJSON["name"] as? String == "Family")
        #expect(patchJSON["restrictions"] as? [String] == [])
        #expect(patchJSON["expiresAt"] is NSNull)
        #expect(patched.name == "Family")
        #expect(patched.restrictions.isEmpty)

        #expect(revokeTransport.requests[0].method == .delete)
        #expect(revokeTransport.requests[0].url.absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links/link-1")
    }

    @Test func memberUpdateSendsRestrictions() async throws {
        let transport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 204,
            headers: [:],
            body: Data()
        ))

        try await makeAPI(transport: transport).putDocumentMember(
            documentID: "doc-1",
            userID: "member-1",
            permission: .viewer,
            restrictions: [geoJSONDocumentRestrictionCopy]
        )

        #expect(transport.requests[0].method == .put)
        let body = try #require(transport.requests[0].body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["permission"] as? String == "viewer")
        #expect(json["restrictions"] as? [String] == ["copy"])
    }

    @Test func shareLinkPatchCanSetFutureExpiry() async throws {
        let transport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("""
            {
              "id":"link-1",
              "name":"Family",
              "permission":"viewer",
              "expiresAt":"2026-10-20T00:00:00Z",
              "createdBy":"user-1",
              "createdAt":"2026-09-25T00:00:00Z",
              "token":"token-1"
            }
            """.utf8)
        ))

        let updated = try await makeAPI(transport: transport).patchDocumentShareLink(
            documentID: "doc-1",
            linkID: "link-1",
            name: "Family",
            expiresAt: "2026-10-20T00:00:00Z"
        )

        #expect(transport.requests[0].method == .patch)
        let body = try #require(transport.requests[0].body)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["name"] as? String == "Family")
        #expect(json["expiresAt"] as? String == "2026-10-20T00:00:00Z")
        #expect(updated.expiresAt == "2026-10-20T00:00:00Z")
    }

    @Test func shareLinkCreationRejectsManagerBeforeSendingRequest() async {
        let transport = CloudAPITestTransport(response: HTTPResponse(
            statusCode: 201,
            headers: [:],
            body: Data()
        ))
        let api = makeAPI(transport: transport)

        await #expect(throws: GeoJSONSharingValidationError.invalidShareLinkPermission) {
            _ = try await api.createDocumentShareLink(
                documentID: "doc-1",
                name: "Manager link",
                permission: .manager,
                expiresAt: nil
            )
        }
        #expect(transport.requests.isEmpty)
    }

    @Test func publishEndpointsUseExpectedMethodsAndBodies() async throws {
        let metadataTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("""
        {
          "id": "pub-1",
          "sourceDocumentId": "doc-1",
          "sourceVersion": 2,
          "userId": "user-1",
          "title": "Title",
          "description": "Desc",
          "slug": "ridge",
          "sizeBytes": 10,
          "visibility": "public",
          "moderationStatus": "approved",
          "reportCount": 0,
          "createdAt": "2026-06-15T00:00:00Z",
          "updatedAt": "2026-06-16T00:00:00Z"
        }
        """.utf8)))
        let publishTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"publishedDocumentId\":\"pub-1\",\"sourceDocumentId\":\"doc-1\",\"sourceVersion\":2,\"slug\":\"ridge\",\"visibility\":\"public\",\"created\":true}".utf8)))
        let patchTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 204, headers: [:], body: Data()))
        let unpublishTransport = CloudAPITestTransport(response: HTTPResponse(statusCode: 204, headers: [:], body: Data()))

        let metadataAPI = makeAPI(transport: metadataTransport)
        let publishAPI = makeAPI(transport: publishTransport)
        let patchAPI = makeAPI(transport: patchTransport)
        let unpublishAPI = makeAPI(transport: unpublishTransport)

        let metadata = try await metadataAPI.getPublishMetadata(documentID: "doc-1")
        _ = try await publishAPI.publishOrRebuildDocument(documentID: "doc-1", requestBody: nil)
        try await patchAPI.patchPublishMetadata(documentID: "doc-1", requestBody: try GeoJSONPublishMetadataPatchRequest(title: "New"))
        try await unpublishAPI.unpublishDocument(documentID: "doc-1")

        #expect(metadata.slug == "ridge")
        #expect(publishTransport.requests[0].method == .put)
        #expect(publishTransport.requests[0].headers["Content-Type"] == GeoJSONHTTPTransport.jsonContentType)
        #expect(publishTransport.requests[0].body == Data())
        #expect(patchTransport.requests[0].method == .patch)
        #expect(unpublishTransport.requests[0].method == .delete)
    }

    @Test func parseFailureMapsMalformedSuccessBody() async {
        let transport = CloudAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{".utf8)))
        let api = makeAPI(transport: transport)

        do {
            _ = try await api.listPrivateDocuments()
            Issue.record("Expected parsing failure")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .parsingFailure(let message, _, _):
                #expect(message == "Failed to parse private document list response")
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }

    @Test func transportErrorBubblesThroughUnchanged() async {
        let transport = ThrowingCloudAPITestTransport(error: GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data()))
        let api = makeAPI(transport: transport)

        await #expect(throws: GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())) {
            _ = try await api.listPrivateDocuments()
        }
    }

    private func makeAPI(transport: any HTTPTransporting) -> GeoJSONCloudAPI {
        GeoJSONCloudAPI(
            endpoints: ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            )),
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            )
        )
    }
}

private final class CloudAPITestTransport: HTTPTransporting {
    let response: HTTPResponse
    private(set) var requests: [HTTPRequest] = []

    init(response: HTTPResponse) {
        self.response = response
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        return response
    }
}

private struct ThrowingCloudAPITestTransport: HTTPTransporting {
    let error: Error

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw error
    }
}
