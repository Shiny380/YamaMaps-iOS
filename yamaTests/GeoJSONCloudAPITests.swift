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
          "ownerUserId": "user-1",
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
                connectionMonitor: nil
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
