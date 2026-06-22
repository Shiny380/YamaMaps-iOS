import Testing
@testable import yama

struct ExternalFileRoutingTests {
    @Test func resolveExternalFileOpenKindRecognizesGPXAndGeoJSON() {
        #expect(resolveExternalFileOpenKind(mimeType: "application/gpx+xml", lastPathComponent: "track.bin") == .gpx)
        #expect(resolveExternalFileOpenKind(mimeType: "application/xml", lastPathComponent: "track.gpx") == .gpx)
        #expect(resolveExternalFileOpenKind(mimeType: "application/xml", lastPathComponent: "track.bin") == nil)
        #expect(resolveExternalFileOpenKind(mimeType: "application/geo+json", lastPathComponent: "canvas.json") == .geoJSON)
        #expect(resolveExternalFileOpenKind(mimeType: "application/json", lastPathComponent: "canvas.geojson") == .geoJSON)
        #expect(resolveExternalFileOpenKind(mimeType: "application/json", lastPathComponent: "canvas.json") == nil)
    }

    @Test func resolveExternalFileDisplayNameStripsFolderPrefixes() {
        #expect(resolveExternalFileDisplayName("folder/track.gpx") == "track.gpx")
        #expect(resolveExternalFileDisplayName("picked/canvas.geojson") == "canvas.geojson")
    }

    @Test func resolveLibraryImportRouteUsesDisplayNameAndFallsBackToPathSegment() {
        #expect(
            resolveLibraryImportRoute(
                mimeType: "application/xml",
                displayName: "folder-track.gpx",
                lastPathComponent: "ignored.bin"
            ) == LibraryImportRoute(kind: .gpx, tab: .activities)
        )
        #expect(
            resolveLibraryImportRoute(
                mimeType: "text/plain",
                displayName: nil,
                lastPathComponent: "picked/canvas.geojson"
            ) == LibraryImportRoute(kind: .geoJSON, tab: .plans)
        )
        #expect(resolveLibraryImportRoute(mimeType: "text/plain", displayName: "notes.txt", lastPathComponent: nil) == nil)
    }

    @Test func resolveExternalGeoJSONImportActionMatchesAndroidOutcomes() {
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-1", activeCanvasRegionID: "region-1", openResult: nil) == .none)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: nil) == .none)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .online) == .openTargetRegion)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .offline) == .openTargetRegion)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .unresolved) == .showError("Imported GeoJSON region not available in app."))
    }

    @Test func geoJSONImportSuccessMessageMatchesAndroidFormatting() {
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-1",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 0
            ) == "Imported Creek survey."
        )
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-2",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 1
            ) == "Imported Creek survey into region region-2. Skipped 1 feature."
        )
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-2",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 3
            ) == "Imported Creek survey into region region-2. Skipped 3 features."
        )
    }
}
