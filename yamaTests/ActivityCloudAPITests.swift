import Foundation
import Testing
@testable import yama

@MainActor
struct ActivityCloudAPITests {
    @Test func createUsesActivityIDOriginalBytesAndGPXContentType() async throws {
        let bytes = Data("<gpx><trk><trkseg><trkpt lat=\"1\" lon=\"2\" /></trkseg></trk></gpx>".utf8)
        let transport = ActivityTestTransport(response: HTTPResponse(statusCode: 201, headers: [:], body: Data("{\"activityId\":\"a-1\",\"version\":0,\"created\":true}".utf8)))
        let api = makeAPI(transport: transport)

        let response = try await api.createActivity(activityID: "a-1", gpx: bytes)

        #expect(response.activityID == "a-1")
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/be/activities/a-1")
        #expect(transport.requests[0].method == .post)
        #expect(transport.requests[0].headers["Content-Type"] == ActivityHTTPTransport.gpxContentType)
        #expect(transport.requests[0].body == bytes)
    }

    @Test func listAndRawDownloadUseExpectedRoutes() async throws {
        let listTransport = ActivityTestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("""
        {"activities":[{"activityId":"a-1","name":"Walk","version":1,"sizeBytes":10,"createdAt":"2026-06-15T00:00:00Z","updatedAt":"2026-06-16T00:00:00Z"}]}
        """.utf8)))
        let rawBytes = Data([0, 1, 2, 255])
        let downloadTransport = ActivityTestTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: rawBytes))

        let list = try await makeAPI(transport: listTransport).listActivities()
        let downloaded = try await makeAPI(transport: downloadTransport).downloadGPX(activityID: "a-1")

        #expect(listTransport.requests[0].url.absoluteString == "https://example.com/v1/be/activities/list")
        #expect(listTransport.requests[0].cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(listTransport.requests[0].headers["Cache-Control"] == "no-cache, no-store, max-age=0")
        #expect(listTransport.requests[0].headers["Pragma"] == "no-cache")
        #expect(list.activities[0].createdAt == "2026-06-15T00:00:00Z")
        #expect(list.activities[0].updatedAt == "2026-06-16T00:00:00Z")
        #expect(downloadTransport.requests[0].url.absoluteString == "https://example.com/v1/be/activities/a-1/gpx")
        #expect(downloaded == rawBytes)
    }

    @Test func cloudActivityFailureMessagesMatchOperation() {
        #expect(activityRestoreFailureMessage(ActivityHTTPError.notFound(statusCode: 404, responseBody: Data())) == "Cloud activity no longer exists.")
        #expect(activityRestoreFailureMessage(RecordingGPXRepositoryError.noValidTrackPoints) == "Cloud activity has no valid track points.")
        #expect(activityOpenFailureMessage(ActivityHTTPError.unauthorized(statusCode: 401, responseBody: Data())) == "Sign in again, then open this activity.")
    }

    @Test func mapsEntitlementAndConflictErrors() {
        #expect(ActivityHTTPTransport.mapError(statusCode: 402, responseBody: Data()) == .entitlementRequired(statusCode: 402, responseBody: Data()))
        #expect(ActivityHTTPTransport.mapError(statusCode: 403, responseBody: Data()) == .entitlementRequired(statusCode: 403, responseBody: Data()))
        #expect(ActivityHTTPTransport.mapError(statusCode: 409, responseBody: Data()) == .contentConflict(statusCode: 409, responseBody: Data()))
    }

    private func makeAPI(transport: any HTTPTransporting) -> ActivityCloudAPI {
        ActivityCloudAPI(
            endpoints: ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"), allowsRuntimeOverride: true)),
            client: SharedAuthenticatedHTTPClient(transport: transport, authRepository: StubSupabaseSessionAuthRepository(), connectionMonitor: nil, serverBaseURL: { "https://example.com" })
        )
    }
}

private final class ActivityTestTransport: HTTPTransporting {
    let response: HTTPResponse
    private(set) var requests: [HTTPRequest] = []

    init(response: HTTPResponse) { self.response = response }
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { requests.append(request); return response }
}
