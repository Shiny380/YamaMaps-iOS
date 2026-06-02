import Foundation
import Testing
@testable import yama

@MainActor
struct BaseMapStylesRepositoryTests {

    @Test func loadCachedStylesParsesStoredSnapshot() throws {
        let store = StubBaseMapStylesCacheStore(snapshot: BaseMapStylesCacheSnapshot(
            rawJSON: #"[{"id":"satellite","name":"Satellite"}]"#,
            contentHash: "hash-1",
            updatedAtEpochMs: 100
        ))
        let repository = BaseMapStylesRepository(
            store: store,
            client: SharedAuthenticatedHTTPClient(
                transport: StubBaseMapStylesHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data())),
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            )
        )

        let styles = try repository.loadCachedStyles()

        #expect(styles == [MapStyle(id: "satellite", label: "Satellite")])
    }

    @Test func refreshStylesFetchesExpectedEndpointAndParsesStyles() async throws {
        let transport = StubBaseMapStylesHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(#"[{"id":"satellite","name":"Satellite"},{"id":"terrain","name":"Terrain"}]"#.utf8)
        ))
        let store = StubBaseMapStylesCacheStore(snapshot: nil)
        let repository = BaseMapStylesRepository(
            store: store,
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            ),
            now: { 1234 }
        )

        let styles = try await repository.refreshStyles()

        #expect(styles == [
            MapStyle(id: "satellite", label: "Satellite"),
            MapStyle(id: "terrain", label: "Terrain")
        ])
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v0/tiles/styles.json")
        #expect(store.savedSnapshots.count == 1)
        #expect(store.savedSnapshots[0].updatedAtEpochMs == 1234)
    }

    @Test func refreshStylesSkipsWriteWhenPayloadHashIsUnchanged() async throws {
        let rawJSON = #"[{"id":"satellite","name":"Satellite"}]"#
        let transport = StubBaseMapStylesHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data(rawJSON.utf8)
        ))
        let store = StubBaseMapStylesCacheStore(snapshot: BaseMapStylesCacheSnapshot(
            rawJSON: rawJSON,
            contentHash: BaseMapStylesStore.hashPayload(rawJSON),
            updatedAtEpochMs: 100
        ))
        let repository = BaseMapStylesRepository(
            store: store,
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            )
        )

        _ = try await repository.refreshStyles()

        #expect(store.savedSnapshots.isEmpty)
    }

    @Test func refreshStylesFailsOnBadStatusCode() async {
        let repository = BaseMapStylesRepository(
            store: StubBaseMapStylesCacheStore(snapshot: nil),
            client: SharedAuthenticatedHTTPClient(
                transport: StubBaseMapStylesHTTPTransport(response: HTTPResponse(statusCode: 500, headers: [:], body: Data())),
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            )
        )

        await #expect(throws: BaseMapStylesRepositoryError.invalidResponse(statusCode: 500)) {
            _ = try await repository.refreshStyles()
        }
    }

    @Test func refreshStylesFailsOnInvalidPayload() async {
        let repository = BaseMapStylesRepository(
            store: StubBaseMapStylesCacheStore(snapshot: nil),
            client: SharedAuthenticatedHTTPClient(
                transport: StubBaseMapStylesHTTPTransport(response: HTTPResponse(
                    statusCode: 200,
                    headers: [:],
                    body: Data(#"[{"id":"satellite"}]"#.utf8)
                )),
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            )
        )

        await #expect(throws: BaseMapStylesRepositoryError.parseFailed) {
            _ = try await repository.refreshStyles()
        }
    }
}

private final class StubBaseMapStylesHTTPTransport: HTTPTransporting {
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

private final class StubBaseMapStylesCacheStore: BaseMapStylesCacheStoring {
    let snapshot: BaseMapStylesCacheSnapshot?
    private(set) var savedSnapshots: [BaseMapStylesCacheSnapshot] = []

    init(snapshot: BaseMapStylesCacheSnapshot?) {
        self.snapshot = snapshot
    }

    func loadSnapshot() throws -> BaseMapStylesCacheSnapshot? {
        snapshot
    }

    func saveSnapshot(_ snapshot: BaseMapStylesCacheSnapshot) throws {
        savedSnapshots.append(snapshot)
    }
}
