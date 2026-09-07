import Foundation

struct ActivityCloudAPI {
    private let endpoints: ServerEndpointBuilder
    private let client: SharedAuthenticatedHTTPClient

    init(endpoints: ServerEndpointBuilder = ServerEndpointBuilder(), client: SharedAuthenticatedHTTPClient) {
        self.endpoints = endpoints
        self.client = client
    }

    func listActivities() async throws -> ActivityCloudListResponse {
        try decode(
            ActivityCloudListResponse.self,
            response: try await send(
                url: try endpoints.activityListURL(),
                cachePolicy: .reloadIgnoringLocalCacheData,
                headers: ["Cache-Control": "no-cache, no-store, max-age=0", "Pragma": "no-cache"]
            ),
            label: "activity list"
        )
    }

    func getActivity(activityID: String) async throws -> ActivityCloudSummary {
        try decode(ActivityCloudSummary.self, response: try await send(url: try endpoints.activityURL(activityID: activityID)), label: "activity")
    }

    func downloadGPX(activityID: String) async throws -> Data {
        try await send(url: try endpoints.activityGPXURL(activityID: activityID)).body
    }

    func createActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        try await upsert(activityID: activityID, gpx: gpx, method: .post)
    }

    func updateActivity(activityID: String, gpx: Data) async throws -> ActivityCloudUpsertResponse {
        try await upsert(activityID: activityID, gpx: gpx, method: .put)
    }

    func deleteActivity(activityID: String) async throws {
        _ = try await send(url: try endpoints.activityURL(activityID: activityID), method: .delete)
    }

    private func upsert(activityID: String, gpx: Data, method: HTTPMethod) async throws -> ActivityCloudUpsertResponse {
        try decode(
            ActivityCloudUpsertResponse.self,
            response: try await send(
                url: try endpoints.activityURL(activityID: activityID),
                method: method,
                headers: ["Content-Type": ActivityHTTPTransport.gpxContentType],
                body: gpx
            ),
            label: "activity upsert"
        )
    }

    private func send(
        url: URL,
        method: HTTPMethod = .get,
        cachePolicy: HTTPCachePolicy = .useProtocolCachePolicy,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPResponse {
        try await ActivityHTTPTransport.execute(
            request: HTTPRequest(url: url, method: method, cachePolicy: cachePolicy, headers: headers, body: body),
            with: client
        )
    }

    private func decode<T: Decodable>(_ type: T.Type, response: HTTPResponse, label: String) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: response.body)
        } catch {
            throw ActivityHTTPError.parsingFailure(message: "Failed to parse \(label) response", responseBody: response.body, underlying: error)
        }
    }
}
