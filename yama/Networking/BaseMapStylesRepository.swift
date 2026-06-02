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
        return Self.parseStyles(from: Data(snapshot.rawJSON.utf8)) ?? []
    }

    func refreshStyles() async throws -> [MapStyle] {
        let response = try await client.send(
            HTTPRequest(url: try endpoints.baseStylesURL(id: "ignored"))
        )

        guard (200..<300).contains(response.statusCode) else {
            throw BaseMapStylesRepositoryError.invalidResponse(statusCode: response.statusCode)
        }

        guard let styles = Self.parseStyles(from: response.body) else {
            throw BaseMapStylesRepositoryError.parseFailed
        }

        let rawJSON = String(decoding: response.body, as: UTF8.self)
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

    static func parseStyles(from data: Data) -> [MapStyle]? {
        guard let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        var styles: [MapStyle] = []
        styles.reserveCapacity(jsonArray.count)

        for item in jsonArray {
            guard let id = item["id"] as? String,
                  let name = item["name"] as? String else {
                return nil
            }
            styles.append(MapStyle(id: id, label: name))
        }

        return styles
    }
}
