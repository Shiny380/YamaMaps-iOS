import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONHTTPTransportTests {

    @Test func executePreservesPutPatchAndDeleteMethods() async throws {
        let transport = RecordingHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data("ok".utf8)))
        let client = makeClient(transport: transport)
        let requestURL = URL(string: "https://example.com/v1/be/geojson/doc-1")!

        _ = try await GeoJSONHTTPTransport.execute(
            request: HTTPRequest(url: requestURL, method: .put, headers: ["Content-Type": GeoJSONHTTPTransport.geoJSONContentType], body: Data("put".utf8)),
            with: client
        )
        _ = try await GeoJSONHTTPTransport.execute(
            request: HTTPRequest(url: requestURL, method: .patch, headers: ["Content-Type": GeoJSONHTTPTransport.jsonContentType], body: Data("patch".utf8)),
            with: client
        )
        _ = try await GeoJSONHTTPTransport.execute(
            request: HTTPRequest(url: requestURL, method: .delete),
            with: client
        )

        #expect(transport.requests.map(\.method) == [.put, .patch, .delete])
        #expect(transport.requests[0].body == Data("put".utf8))
        #expect(transport.requests[1].body == Data("patch".utf8))
        #expect(transport.requests[2].body == nil)
    }

    @Test func mapErrorMapsExpectedStatusCodes() {
        assertStatusMapping(statusCode: 400, expected: .invalidRequest)
        assertStatusMapping(statusCode: 401, expected: .unauthorized)
        assertStatusMapping(statusCode: 404, expected: .notFound)
        assertStatusMapping(statusCode: 409, expected: .conflict)
        assertStatusMapping(statusCode: 413, expected: .documentTooLarge)
        assertStatusMapping(statusCode: 503, expected: .serverFailure)
        assertStatusMapping(statusCode: 418, expected: .unexpectedResponse)
    }

    @Test func executeMapsNonSuccessResponses() async {
        let body = Data("bad".utf8)
        let transport = RecordingHTTPTransport(response: HTTPResponse(statusCode: 413, headers: [:], body: body))
        let client = makeClient(transport: transport)

        do {
            _ = try await GeoJSONHTTPTransport.execute(request: HTTPRequest(url: URL(string: "https://example.com")!), with: client)
            Issue.record("Expected documentTooLarge error")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .documentTooLarge(let statusCode, let responseBody):
                #expect(statusCode == 413)
                #expect(responseBody == body)
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }

    @Test func executeWrapsTransportFailuresAsNetworkFailure() async {
        let client = makeClient(transport: ThrowingRecordingHTTPTransport(error: URLError(.notConnectedToInternet)))

        do {
            _ = try await GeoJSONHTTPTransport.execute(request: HTTPRequest(url: URL(string: "https://example.com")!), with: client)
            Issue.record("Expected networkFailure error")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .networkFailure(let underlying as URLError):
                #expect(underlying.code == .notConnectedToInternet)
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }

    @Test func executeRethrowsAlreadyMappedGeoJSONError() async {
        let client = makeClient(transport: ThrowingRecordingHTTPTransport(error: GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())))

        do {
            _ = try await GeoJSONHTTPTransport.execute(request: HTTPRequest(url: URL(string: "https://example.com")!), with: client)
            Issue.record("Expected notFound error")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .notFound(let statusCode, _):
                #expect(statusCode == 404)
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }

    private func assertStatusMapping(statusCode: Int, expected: ExpectedErrorCase) {
        let error = GeoJSONHTTPTransport.mapError(statusCode: statusCode, responseBody: Data())
        switch (expected, error) {
        case (.invalidRequest, .invalidRequest(let actual, _)),
             (.unauthorized, .unauthorized(let actual, _)),
             (.notFound, .notFound(let actual, _)),
             (.conflict, .conflict(let actual, _)),
             (.documentTooLarge, .documentTooLarge(let actual, _)),
             (.serverFailure, .serverFailure(let actual, _)),
             (.unexpectedResponse, .unexpectedResponse(let actual, _)):
            #expect(actual == statusCode)
        default:
            Issue.record("Unexpected mapping for status \(statusCode): \(error)")
        }
    }

    private func makeClient(transport: any HTTPTransporting) -> SharedAuthenticatedHTTPClient {
        SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )
    }

    private enum ExpectedErrorCase {
        case invalidRequest
        case unauthorized
        case notFound
        case conflict
        case documentTooLarge
        case serverFailure
        case unexpectedResponse
    }
}

private final class RecordingHTTPTransport: HTTPTransporting {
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

private struct ThrowingRecordingHTTPTransport: HTTPTransporting {
    let error: Error

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw error
    }
}
