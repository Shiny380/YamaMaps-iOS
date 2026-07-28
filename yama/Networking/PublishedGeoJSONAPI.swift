import Foundation

struct PublishedGeoJSONAPI {
    private let endpoints: ServerEndpointBuilder
    private let client: SharedAuthenticatedHTTPClient

    init(
        endpoints: ServerEndpointBuilder? = nil,
        client: SharedAuthenticatedHTTPClient
    ) {
        self.endpoints = endpoints ?? ServerEndpointBuilder()
        self.client = client
    }

    func listPublishedDocuments() async throws -> GeoJSONPublishedDocumentListResponse {
        try await listPublishedDocuments(query: try GeoJSONPublishedListQuery(limit: 20, offset: 0))
    }

    func listPublishedDocuments(
        query: GeoJSONPublishedListQuery
    ) async throws -> GeoJSONPublishedDocumentListResponse {
        let response = try await send(
            url: try endpoints.publishedGeoJSONListURL(
                title: query.title,
                bbox: query.bbox?.toQueryValue(),
                limit: query.limit,
                offset: query.offset
            )
        )
        return try GeoJSONModelParser.parsePublishedDocumentListResponse(response.body)
    }

    func getPublishedDocument(slug: String) async throws -> GeoJSONPublishedDocumentDetail {
        let response = try await send(url: try endpoints.publishedGeoJSONDetailURL(slug: slug))
        return try GeoJSONModelParser.parsePublishedDocumentDetail(response.body)
    }

    func downloadPublishedDocumentGeoJSON(slug: String) async throws -> String {
        let response = try await send(url: try endpoints.publishedGeoJSONDownloadURL(slug: slug))
        return try GeoJSONModelParser.string(from: response.body, label: "published document GeoJSON")
    }

    func reportPublishedDocument(
        slug: String,
        requestBody: GeoJSONPublishedReportRequest
    ) async throws -> GeoJSONPublishedReportResponse {
        let response = try await send(
            url: try endpoints.publishedGeoJSONReportURL(slug: slug),
            method: .post,
            headers: ["Content-Type": GeoJSONHTTPTransport.jsonContentType],
            body: try requestBody.encodedData()
        )
        return try GeoJSONModelParser.parsePublishedReportResponse(response.body)
    }

    private func send(
        url: URL,
        method: HTTPMethod = .get,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPResponse {
        try await GeoJSONHTTPTransport.execute(
            request: HTTPRequest(url: url, method: method, headers: headers, body: body),
            with: client
        )
    }
}
