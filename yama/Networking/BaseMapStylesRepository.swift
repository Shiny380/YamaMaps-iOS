import Foundation

enum BaseMapStylesRepositoryError: Error, Equatable {
    case invalidResponse(statusCode: Int)
    case parseFailed
}

struct BaseMapStylesRepository {
    private let store: any BaseMapStylesCacheStoring
    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder
    private let now: () -> Int64

    init(
        store: any BaseMapStylesCacheStoring = BaseMapStylesStore(),
        client: SharedAuthenticatedHTTPClient,
        endpoints: ServerEndpointBuilder = ServerEndpointBuilder(),
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.store = store
        self.client = client
        self.endpoints = endpoints
        self.now = now
    }

    func loadCachedStyles() throws -> [MapStyle] {
        guard let snapshot = try store.loadSnapshot() else {
            return []
        }
        return BaseMapStylesStore.parseStyles(rawJSON: snapshot.rawJSON) ?? []
    }

    func refreshStyles(forceRefresh: Bool = false) async throws -> [MapStyle] {
        let headers = forceRefresh
            ? [
                "Cache-Control": "no-cache, no-store, max-age=0",
                "Pragma": "no-cache"
            ]
            : [:]
        let response = try await client.send(
            HTTPRequest(
                url: try endpoints.baseStylesURL(id: "ignored"),
                cachePolicy: forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                headers: headers
            )
        )

        guard (200..<300).contains(response.statusCode) else {
            throw BaseMapStylesRepositoryError.invalidResponse(statusCode: response.statusCode)
        }

        let rawJSON = String(decoding: response.body, as: UTF8.self)
        guard let styles = BaseMapStylesStore.parseStyles(rawJSON: rawJSON) else {
            throw BaseMapStylesRepositoryError.parseFailed
        }

        let nextHash = NetworkCacheSupport.hashPayload(rawJSON)
        let currentSnapshot = try store.loadSnapshot()
        if currentSnapshot?.contentHash != nextHash {
            try store.saveSnapshot(
                BaseMapStylesCacheSnapshot(
                    rawJSON: rawJSON,
                    contentHash: nextHash,
                    updatedAtEpochMs: now()
                )
            )
        }

        return styles
    }
}
