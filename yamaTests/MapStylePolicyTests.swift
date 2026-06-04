import Foundation
import Testing
@testable import yama

@MainActor
struct MapStylePolicyTests {
    private let endpoints = ServerEndpointBuilder(
        environmentProvider: RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
    )

    @Test func onlineSelectionPrefersSavedStyleWhenStillAllowed() {
        let selection = resolveOnlineStyleSelection(
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite")
            ],
            onlineRegion: NavRegion(
                id: "region-1",
                name: "Region One",
                bounds: nil,
                available: true,
                subRegions: [],
                availableStyleIDs: ["terrain", "satellite"],
                defaultStyleID: "terrain",
                info: nil
            ),
            preferredStyleID: "satellite",
            endpoints: endpoints
        )

        #expect(selection == ResolvedStyleSelection(
            styleID: "satellite",
            styleURI: "https://example.com/v0/tiles/styles/satellite/style.json"
        ))
    }

    @Test func onlineSelectionFallsBackToRegionDefaultWhenSavedStyleIsIllegal() {
        let selection = resolveOnlineStyleSelection(
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite")
            ],
            onlineRegion: NavRegion(
                id: "region-1",
                name: "Region One",
                bounds: nil,
                available: true,
                subRegions: [],
                availableStyleIDs: ["terrain"],
                defaultStyleID: "terrain",
                info: nil
            ),
            preferredStyleID: "satellite",
            endpoints: endpoints
        )

        #expect(selection == ResolvedStyleSelection(
            styleID: "terrain",
            styleURI: "https://example.com/v0/tiles/styles/terrain/style.json"
        ))
    }

    @Test func onlineSelectionUsesFirstAllowedRegionStylePresentGlobally() {
        let selection = resolveOnlineStyleSelection(
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "topo", label: "Topo")
            ],
            onlineRegion: NavRegion(
                id: "region-1",
                name: "Region One",
                bounds: nil,
                available: true,
                subRegions: [],
                availableStyleIDs: ["missing", "topo", "terrain"],
                defaultStyleID: nil,
                info: nil
            ),
            preferredStyleID: nil,
            endpoints: endpoints
        )

        #expect(selection == ResolvedStyleSelection(
            styleID: "topo",
            styleURI: "https://example.com/v0/tiles/styles/topo/style.json"
        ))
    }

    @Test func onlineSelectionFallsBackToFirstGlobalStyleWhenRegionHasNoRestrictions() {
        let selection = resolveOnlineStyleSelection(
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite")
            ],
            onlineRegion: NavRegion(
                id: "region-1",
                name: "Region One",
                bounds: nil,
                available: true,
                subRegions: [],
                availableStyleIDs: [],
                defaultStyleID: nil,
                info: nil
            ),
            preferredStyleID: nil,
            endpoints: endpoints
        )

        #expect(selection == ResolvedStyleSelection(
            styleID: "terrain",
            styleURI: "https://example.com/v0/tiles/styles/terrain/style.json"
        ))
    }

    @Test func availableBaseMapsPreserveRegionOrderAndFilterMissingGlobals() {
        let styles = resolveAvailableBaseMapStyles(
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite"),
                MapStyle(id: "topo", label: "Topo")
            ],
            onlineRegion: NavRegion(
                id: "region-1",
                name: "Region One",
                bounds: nil,
                available: true,
                subRegions: [],
                availableStyleIDs: ["topo", "missing", "terrain"],
                defaultStyleID: nil,
                info: nil
            )
        )

        #expect(styles == [
            MapStyle(id: "topo", label: "Topo"),
            MapStyle(id: "terrain", label: "Terrain")
        ])
    }
}
