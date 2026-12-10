import Foundation
import Testing
@testable import yama

@MainActor
struct PublishedGeoJSONAPITests {

    @Test func listPublishedDocumentsUsesDefaultQueryAndParsesResponse() async throws {
        let transport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"documents\":[],\"limit\":20,\"offset\":0}".utf8)))
        let api = makeAPI(transport: transport)

        let response = try await api.listPublishedDocuments()

        #expect(response.limit == 20)
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/be/published/geojson?limit=20&offset=0")
    }

    @Test func listPublishedDocumentsFormatsBBoxQuery() async throws {
        let transport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"documents\":[],\"limit\":20,\"offset\":0}".utf8)))
        let api = makeAPI(transport: transport)

        _ = try await api.listPublishedDocuments(query: try GeoJSONPublishedListQuery(
            title: "ridge",
            bbox: GeoJSONBoundingBox(minLongitude: 149.0, minLatitude: -35.0, maxLongitude: 149.5, maxLatitude: -34.5)
        ))

        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/be/published/geojson?title=ridge&bbox=149%2C-35%2C149.5%2C-34.5&limit=20&offset=0")
    }

    @Test func detailAndDownloadUseExpectedRoutes() async throws {
        let detailTransport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"slug\":\"ridge\",\"title\":\"Ridge\",\"description\":\"\",\"sizeBytes\":1,\"geoJson\":{\"type\":\"FeatureCollection\",\"features\":[]}}".utf8)))
        let downloadTransport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("raw".utf8)))
        let detailAPI = makeAPI(transport: detailTransport)
        let downloadAPI = makeAPI(transport: downloadTransport)

        let detail = try await detailAPI.getPublishedDocument(slug: "ridge")
        let download = try await downloadAPI.downloadPublishedDocumentGeoJSON(slug: "ridge")

        #expect(detail.slug == "ridge")
        #expect(download == "raw")
        #expect(detailTransport.requests[0].url.absoluteString == "https://example.com/v1/be/published/geojson/ridge")
        #expect(downloadTransport.requests[0].url.absoluteString == "https://example.com/v1/be/published/geojson/ridge/geojson")
    }

    @Test func reportUsesPostAndOmitsBlankDetails() async throws {
        let transport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{\"reported\":true,\"updatedExisting\":false,\"moderationStatus\":\"pending\",\"reportCount\":1}".utf8)))
        let api = makeAPI(transport: transport)

        let response = try await api.reportPublishedDocument(
            slug: "ridge",
            requestBody: GeoJSONPublishedReportRequest(reason: .spam, details: "   ")
        )

        #expect(response.reported)
        #expect(transport.requests[0].method == .post)
        #expect(transport.requests[0].headers["Content-Type"] == GeoJSONHTTPTransport.jsonContentType)

        let requestBody = try #require(transport.requests[0].body)
        let jsonObject = try JSONSerialization.jsonObject(with: requestBody)
        let json = try #require(jsonObject as? [String: Any])
        #expect(json["reason"] as? String == "spam")
        #expect(json["details"] == nil)
    }

    @Test func malformedSuccessBodyMapsToParsingFailure() async {
        let transport = PublishedAPITestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("{".utf8)))
        let api = makeAPI(transport: transport)

        do {
            _ = try await api.getPublishedDocument(slug: "ridge")
            Issue.record("Expected parsing failure")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .parsingFailure(let message, _, _):
                #expect(message == "Failed to parse published document detail response")
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }

    private func makeAPI(transport: any HTTPTransporting) -> PublishedGeoJSONAPI {
        PublishedGeoJSONAPI(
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

private final class PublishedAPITestTransport: HTTPTransporting {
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
