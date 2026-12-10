import Foundation
import Testing
@testable import yama

@MainActor
struct AvailableRegionsRepositoryTests {

    @Test func loadCachedRegionsParsesStoredSnapshot() throws {
        let payload = """
        {
          "provider-a": {
            "name": "Provider A",
            "nav_regions": [
              {
                "tile_id": "region-1",
                "name": "Region 1",
                "available": false
              }
            ]
          }
        }
        """
        let store = StubAvailableRegionsCacheStore(snapshot: AvailableRegionsCacheSnapshot(
            rawJSON: payload,
            contentHash: "hash-1",
            updatedAtEpochMs: 100
        ))
        let repository = AvailableRegionsRepository(
            store: store,
            client: SharedAuthenticatedHTTPClient(
                transport: StubAvailableRegionsHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data())),
                authRepository: StubSupabaseSessionAuthRepository(),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            )
        )

        let providers = try #require(try repository.loadCachedRegions())

        #expect(providers.count == 1)
        #expect(providers[0].id == "provider-a")
    }

    @Test func refreshRegionsFetchesExpectedEndpointAndParsesProviders() async throws {
        let payload = """
        {
          "provider-a": {
            "name": "Provider A",
            "nav_regions": [
              {
                "tile_id": "region-1",
                "name": "Region 1",
                "bounds": { "north": 1, "east": 2, "south": 3, "west": 4 },
                "access": "pro",
                "available_styles": ["satellite", "", "terrain"],
                "default_style": " terrain ",
                "info": {
                  "description": "Desc",
                  "dem_precision": "10m",
                  "conditions_report": {
                    "name": "Report",
                    "description": "Weather",
                    "url": "https://example.com/report"
                  }
                }
              }
            ]
          },
          "provider-b": {
            "name": "   ",
            "nav_regions": []
          },
          "skip-me": 1
        }
        """
        let transport = StubAvailableRegionsHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data(payload.utf8)))
        let store = StubAvailableRegionsCacheStore(snapshot: nil)
        let repository = makeRepository(transport: transport, store: store, now: { 1234 })

        let result = try await repository.refreshRegions()
        let providers = result.providers

        #expect(result.changed)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/available_regions")
        #expect(store.savedSnapshots.count == 1)
        #expect(store.savedSnapshots[0].updatedAtEpochMs == 1234)
        #expect(providers.count == 2)
        let providerA = providers.first { $0.id == "provider-a" }!
        #expect(providerA.name == "Provider A")
        #expect(providerA.navRegions.count == 1)
        let region = providerA.navRegions[0]
        #expect(region.id == "region-1")
        #expect(region.name == "Region 1")
        #expect(region.availableStyleIDs == ["satellite", "terrain"])
        #expect(region.defaultStyleID == "terrain")
        #expect(region.access == .pro)
        #expect(region.info?.conditionsReport?.url == "https://example.com/report")
        let providerB = providers.first { $0.id == "provider-b" }!
        #expect(providerB.name == "provider-b")
    }


    @Test func parseProvidersDisplaysOptionalNonLatinNamesRecursively() throws {
        let payload = """
        {
          "provider-a": {
            "nav_regions": [
              {
                "name": "Japan",
                "name:nonlatin": " 日本 ",
                "subRegions": [
                  { "name": "Hakuba", "name:nonlatin": "白馬", "available": false }
                ]
              }
            ]
          }
        }
        """

        let providers = try #require(AvailableRegionsRepository.parseProviders(from: Data(payload.utf8)))
        let japan = try #require(providers.first?.navRegions.first)
        let hakuba = try #require(japan.subRegions.first)

        #expect(japan.name == "Japan")
        #expect(japan.nameNonLatin == "日本")
        #expect(japan.displayName == "日本  ·  Japan")
        #expect(hakuba.name == "Hakuba")
        #expect(hakuba.nameNonLatin == "白馬")
        #expect(hakuba.displayName == "白馬  ·  Hakuba")
    }

    @Test func parseProvidersFallsBackWhenNonLatinNamesAreMissingOrBlank() throws {
        let payload = """
        {
          "provider-a": {
            "nav_regions": [
              { "name": "Australia", "available": false },
              { "name": "Japan", "name:nonlatin": "  ", "available": false },
              { "name": "Korea", "name:nonlatin": null, "available": false }
            ]
          }
        }
        """

        let providers = try #require(AvailableRegionsRepository.parseProviders(from: Data(payload.utf8)))
        let regions = providers[0].navRegions
        #expect(regions.map(\.displayName) == ["Australia", "Japan", "Korea"])
        #expect(regions.allSatisfy { $0.nameNonLatin == nil })
    }


    @Test func parseProvidersDisplaysOptionalCountryFlags() throws {
        let payload = """
        {
          "provider-a": {
            "nav_regions": [
              {
                "name": "Japan",
                "name:nonlatin": "日本",
                "country_code": " jp ",
                "subRegions": [
                  { "name": "Hakuba", "name:nonlatin": "白馬", "available": false }
                ]
              },
              { "name": "Australia", "country_code": "AU", "available": false }
            ]
          }
        }
        """

        let providers = try #require(AvailableRegionsRepository.parseProviders(from: Data(payload.utf8)))
        let japan = providers[0].navRegions[0]
        #expect(japan.name == "Japan")
        #expect(japan.countryCode == "JP")
        #expect(japan.flagEmoji == "🇯🇵")
        #expect(japan.displayName == "日本  ·  Japan")
        #expect(japan.displayLabel == "🇯🇵 日本  ·  Japan")

        let hakuba = try #require(japan.subRegions.first)
        #expect(hakuba.flagEmoji == nil)
        #expect(hakuba.displayLabel == "白馬  ·  Hakuba")
        #expect(providers[0].navRegions[1].displayLabel == "🇦🇺 Australia")
    }

    @Test func parseProvidersIgnoresInvalidAndMissingCountryCodes() throws {
        let payload = """
        {
          "provider-a": {
            "nav_regions": [
              { "name": "No code", "available": false },
              { "name": "Blank", "country_code": "  ", "available": false },
              { "name": "Unknown", "country_code": "ZZ", "available": false },
              { "name": "Malformed", "country_code": "JPN", "available": false },
              { "name": "Null", "country_code": null, "available": false }
            ]
          }
        }
        """

        let providers = try #require(AvailableRegionsRepository.parseProviders(from: Data(payload.utf8)))
        let regions = providers[0].navRegions
        #expect(regions.map(\.displayLabel) == ["No code", "Blank", "Unknown", "Malformed", "Null"])
        #expect(regions.allSatisfy { $0.flagEmoji == nil })
    }


    @Test func regionLabelsSupportAllNameModesAndFlagVisibility() {
        let region = NavRegion(
            id: "japan", name: "Japan", bounds: nil, available: false,
            subRegions: [], availableStyleIDs: [], defaultStyleID: nil, info: nil,
            nameNonLatin: "日本", countryCode: "JP"
        )
        let labels = RegionNameDisplayMode.allCases.map {
            region.formattedDisplayLabel(preferences: RegionDisplayPreferences(nameMode: $0))
        }
        #expect(labels == ["🇯🇵 日本  ·  Japan", "🇯🇵 Japan", "🇯🇵 日本", "🇯🇵 Japan  ·  日本"])
        #expect(region.formattedDisplayLabel(
            preferences: RegionDisplayPreferences(nameMode: .englishNative, showFlags: false)
        ) == "Japan  ·  日本")

        let englishOnly = NavRegion(
            id: "nz", name: "New Zealand", bounds: nil, available: false,
            subRegions: [], availableStyleIDs: [], defaultStyleID: nil, info: nil
        )
        #expect(englishOnly.formattedDisplayLabel(
            preferences: RegionDisplayPreferences(nameMode: .nativeOnly, showFlags: false)
        ) == "New Zealand")
    }

    @Test func parseProvidersPreservesTopLevelJSONOrder() throws {
        let payload = """
        {
          "provider-c": { "name": "Provider C", "nav_regions": [] },
          "provider-a": { "name": "Provider A", "nav_regions": [] },
          "provider-b": { "name": "Provider B", "nav_regions": [] }
        }
        """

        let providers = try #require(AvailableRegionsRepository.parseProviders(from: Data(payload.utf8)))

        #expect(providers.map(\.id) == ["provider-c", "provider-a", "provider-b"])
    }

    @Test func refreshRegionsSkipsWriteWhenPayloadHashIsUnchanged() async throws {
        let payload = """
        {
          "provider-a": {
            "name": "Provider A",
            "nav_regions": []
          }
        }
        """
        let transport = StubAvailableRegionsHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data(payload.utf8)))
        let store = StubAvailableRegionsCacheStore(snapshot: AvailableRegionsCacheSnapshot(
            rawJSON: payload,
            contentHash: BaseMapStylesStore.hashPayload(payload),
            updatedAtEpochMs: 100
        ))
        let repository = makeRepository(transport: transport, store: store)

        let result = try await repository.refreshRegions()

        #expect(!result.changed)
        #expect(store.savedSnapshots.isEmpty)
    }

    @Test func refreshRegionsFailsOnInvalidPayload() async {
        let payload = """
        {
          "provider-a": 1
        }
        """
        let repository = makeRepository(
            transport: StubAvailableRegionsHTTPTransport(
                response: HTTPResponse(statusCode: 200, headers: [:], body: Data(payload.utf8))
            ),
            store: StubAvailableRegionsCacheStore(snapshot: nil)
        )

        await #expect(throws: AvailableRegionsRepositoryError.parseFailed) {
            _ = try await repository.refreshRegions()
        }
    }

    @Test func refreshRegionsDropsInvalidConditionsReportURLAndAllowsUnavailableLeafWithoutBounds() async throws {
        let payload = """
        {
          "provider-a": {
            "name": "Provider A",
            "nav_regions": [
              {
                "tile_id": "region-1",
                "name": "Region 1",
                "available": false,
                "info": {
                  "conditions_report": {
                    "url": "file:///bad"
                  }
                }
              }
            ]
          }
        }
        """
        let repository = makeRepository(
            transport: StubAvailableRegionsHTTPTransport(
                response: HTTPResponse(statusCode: 200, headers: [:], body: Data(payload.utf8))
            ),
            store: StubAvailableRegionsCacheStore(snapshot: nil)
        )

        let result = try await repository.refreshRegions()
        let providers = result.providers

        #expect(providers[0].navRegions[0].bounds == nil)
        #expect(providers[0].navRegions[0].info == nil)
    }

    private func makeRepository(
        transport: StubAvailableRegionsHTTPTransport,
        store: StubAvailableRegionsCacheStore,
        now: @escaping () -> Int64 = { 0 }
    ) -> AvailableRegionsRepository {
        AvailableRegionsRepository(
            store: store,
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            ),
            now: now
        )
    }
}

private final class StubAvailableRegionsHTTPTransport: HTTPTransporting {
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

private final class StubAvailableRegionsCacheStore: AvailableRegionsCacheStoring {
    let snapshot: AvailableRegionsCacheSnapshot?
    private(set) var savedSnapshots: [AvailableRegionsCacheSnapshot] = []

    init(snapshot: AvailableRegionsCacheSnapshot?) {
        self.snapshot = snapshot
    }

    func loadSnapshot() throws -> AvailableRegionsCacheSnapshot? {
        snapshot
    }

    func saveSnapshot(_ snapshot: AvailableRegionsCacheSnapshot) throws {
        savedSnapshots.append(snapshot)
    }
}
