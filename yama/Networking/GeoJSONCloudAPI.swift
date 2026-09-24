import Foundation

@MainActor
protocol GeoJSONSharingDataSource {
    func listDocumentMembers(documentID: String) async throws -> GeoJSONDocumentMembersResponse
    func putDocumentMember(
        documentID: String,
        userID: String,
        permission: GeoJSONDocumentPermission
    ) async throws
    func deleteDocumentMember(documentID: String, userID: String) async throws
    func searchUsers(query: String) async throws -> [GeoJSONUserSearchResult]
}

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
        geoJSON: String,
        expectedVersion: Int? = nil
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        var headers = ["Content-Type": GeoJSONHTTPTransport.geoJSONContentType]
        if let expectedVersion {
            headers["If-Match"] = "\"\(expectedVersion)\""
        }
        let response = try await send(
            url: try endpoints.geoJSONPrivateDocumentURL(documentID: documentID),
            method: .put,
            headers: headers,
            body: Data(geoJSON.utf8)
        )
        return try GeoJSONModelParser.parsePrivateDocumentUpsertResponse(response.body)
    }

    func deletePrivateDocument(documentID: String, expectedVersion: Int? = nil) async throws {
        var headers: [String: String] = [:]
        if let expectedVersion {
            headers["If-Match"] = "\"\(expectedVersion)\""
        }
        _ = try await send(
            url: try endpoints.geoJSONPrivateDocumentURL(documentID: documentID),
            method: .delete,
            headers: headers
        )
    }

    func getPublishMetadata(documentID: String) async throws -> GeoJSONPublishMetadata {
        let response = try await send(url: try endpoints.geoJSONPublishURL(documentID: documentID))
        return try GeoJSONModelParser.parsePublishMetadata(response.body)
    }

    func publishOrRebuildDocument(
        documentID: String,
        requestBody: GeoJSONPublishUpsertRequest?,
        expectedVersion: Int? = nil
    ) async throws -> GeoJSONPublishUpsertResponse {
        var headers = ["Content-Type": GeoJSONHTTPTransport.jsonContentType]
        if let expectedVersion {
            headers["If-Match"] = "\"\(expectedVersion)\""
        }
        let response = try await send(
            url: try endpoints.geoJSONPublishURL(documentID: documentID),
            method: .put,
            headers: headers,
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

    func listDocumentMembers(documentID: String) async throws -> GeoJSONDocumentMembersResponse {
        let response = try await send(url: try endpoints.geoJSONDocumentMembersURL(documentID: documentID))
        return try GeoJSONSharingModelParser.parseMembersResponse(response.body)
    }

    func putDocumentMember(
        documentID: String,
        userID: String,
        permission: GeoJSONDocumentPermission
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["permission": permission.rawValue])
        _ = try await send(
            url: try endpoints.geoJSONDocumentMemberURL(documentID: documentID, userID: userID),
            method: .put,
            headers: ["Content-Type": GeoJSONHTTPTransport.jsonContentType],
            body: body
        )
    }

    func deleteDocumentMember(documentID: String, userID: String) async throws {
        _ = try await send(
            url: try endpoints.geoJSONDocumentMemberURL(documentID: documentID, userID: userID),
            method: .delete
        )
    }

    func searchUsers(query: String) async throws -> [GeoJSONUserSearchResult] {
        let response = try await send(url: try endpoints.userSearchURL(query: query))
        return try GeoJSONSharingModelParser.parseUserSearchResponse(response.body)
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

extension GeoJSONCloudAPI: GeoJSONSharingDataSource {}
