import Foundation

struct GeoJSONCloudAPI {
    private let endpoints: ServerEndpointBuilder
    private let client: SharedAuthenticatedHTTPClient

    init(
        endpoints: ServerEndpointBuilder = ServerEndpointBuilder(),
        client: SharedAuthenticatedHTTPClient
    ) {
        self.endpoints = endpoints
        self.client = client
    }

    func listPrivateDocuments() async throws -> GeoJSONPrivateDocumentListResponse {
        let response = try await send(
            url: try endpoints.geoJSONPrivateListURL(),
            cachePolicy: .reloadIgnoringLocalCacheData,
            headers: ["Cache-Control": "no-cache, no-store, max-age=0", "Pragma": "no-cache"]
        )
        return try GeoJSONModelParser.parsePrivateDocumentListResponse(response.body)
    }

    func getPrivateDocumentDetail(documentID: String) async throws -> GeoJSONPrivateDocumentDetail {
        let response = try await send(url: try endpoints.geoJSONPrivateDocumentURL(documentID: documentID))
        return try GeoJSONModelParser.parsePrivateDocumentDetail(response.body)
    }

    func downloadPrivateDocumentGeoJSON(documentID: String) async throws -> String {
        let response = try await send(url: try endpoints.geoJSONPrivateDocumentDownloadURL(documentID: documentID))
        return try GeoJSONModelParser.string(from: response.body, label: "private document GeoJSON")
    }

    func createPrivateDocument(geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        let response = try await send(
            url: try endpoints.geoJSONPrivateCreateURL(),
            method: .post,
            headers: ["Content-Type": GeoJSONHTTPTransport.geoJSONContentType],
            body: Data(geoJSON.utf8)
        )
        return try GeoJSONModelParser.parsePrivateDocumentUpsertResponse(response.body)
    }

    func updatePrivateDocument(
        documentID: String,
        geoJSON: String
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        let response = try await send(
            url: try endpoints.geoJSONPrivateDocumentURL(documentID: documentID),
            method: .put,
            headers: ["Content-Type": GeoJSONHTTPTransport.geoJSONContentType],
            body: Data(geoJSON.utf8)
        )
        return try GeoJSONModelParser.parsePrivateDocumentUpsertResponse(response.body)
    }

    func deletePrivateDocument(documentID: String) async throws {
        _ = try await send(
            url: try endpoints.geoJSONPrivateDocumentURL(documentID: documentID),
            method: .delete
        )
    }

    func getPublishMetadata(documentID: String) async throws -> GeoJSONPublishMetadata {
        let response = try await send(url: try endpoints.geoJSONPublishURL(documentID: documentID))
        return try GeoJSONModelParser.parsePublishMetadata(response.body)
    }

    func publishOrRebuildDocument(
        documentID: String,
        requestBody: GeoJSONPublishUpsertRequest?
    ) async throws -> GeoJSONPublishUpsertResponse {
        let response = try await send(
            url: try endpoints.geoJSONPublishURL(documentID: documentID),
            method: .put,
            headers: ["Content-Type": GeoJSONHTTPTransport.jsonContentType],
            body: try requestBody?.encodedData() ?? Data()
        )
        return try GeoJSONModelParser.parsePublishUpsertResponse(response.body)
    }

    func patchPublishMetadata(
        documentID: String,
        requestBody: GeoJSONPublishMetadataPatchRequest
    ) async throws {
        _ = try await send(
            url: try endpoints.geoJSONPublishURL(documentID: documentID),
            method: .patch,
            headers: ["Content-Type": GeoJSONHTTPTransport.jsonContentType],
            body: try requestBody.encodedData()
        )
    }

    func unpublishDocument(documentID: String) async throws {
        _ = try await send(
            url: try endpoints.geoJSONPublishURL(documentID: documentID),
            method: .delete
        )
    }

    private func send(
        url: URL,
        method: HTTPMethod = .get,
        cachePolicy: HTTPCachePolicy = .useProtocolCachePolicy,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPResponse {
        try await GeoJSONHTTPTransport.execute(
            request: HTTPRequest(url: url, method: method, cachePolicy: cachePolicy, headers: headers, body: body),
            with: client
        )
    }
}
