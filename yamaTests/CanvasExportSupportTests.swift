import Foundation
import Testing
@testable import yama

struct CanvasExportSupportTests {
    @Test func canExportCommittedDrawingsRequiresCommittedDrawingsAndNoActiveStroke() {
        #expect(canExportCommittedDrawings(hasCommittedDrawings: false, hasActiveStroke: false) == false)
        #expect(canExportCommittedDrawings(hasCommittedDrawings: true, hasActiveStroke: true) == false)
        #expect(canExportCommittedDrawings(hasCommittedDrawings: true, hasActiveStroke: false) == true)
    }

    @Test func savedCanvasExportScopesOnlyIncludeEntireCanvas() {
        #expect(savedCanvasExportScopes() == [.entireCanvas])
    }

    @Test func drawingExportFormatsIncludeGPXOnlyForSelectedTrackableDrawing() {
        let selectedLine = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [
                GeoPoint(latitude: -36.85, longitude: 174.76),
                GeoPoint(latitude: -36.851, longitude: 174.761)
            ]
        )

        #expect(
            drawingExportFormats(
                drawings: [selectedLine],
                scope: .selectedDrawing,
                selectedDrawingID: selectedLine.id
            ) == [.geoJSON, .gpx]
        )
        #expect(
            drawingExportFormats(
                drawings: [selectedLine],
                scope: .entireCanvas,
                selectedDrawingID: selectedLine.id
            ) == [.geoJSON]
        )
        #expect(savedCanvasExportFormats() == [.geoJSON])
    }

    @Test func resolveInitialExportScopeFallsBackWhenSelectedDrawingUnavailable() {
        #expect(
            resolveInitialExportScope(
                availableScopes: savedCanvasExportScopes(),
                preferredScope: .selectedDrawing,
                hasSelectedDrawing: false
            ) == .entireCanvas
        )
    }

    @Test func buildDrawingExportFileNameAndNormalizeHonorSelectedFormat() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let exportDate = calendar.date(from: DateComponents(year: 2026, month: 4, day: 22))!

        let fileName = buildDrawingExportFileName(
            regionID: "region-42",
            canvasName: "Survey notes",
            selectedDrawingID: "12",
            scope: .selectedDrawing,
            format: .gpx,
            exportDate: exportDate,
            calendar: calendar
        )

        #expect(fileName == "region-42_Survey-notes_drawing-12_2026-04-22.gpx")
        #expect(normalizeDrawingExportFileName("field-export.geojson", format: .gpx) == "field-export.gpx")
        #expect(stripDrawingExportFileExtension(" field-export.gpx ") == "field-export")
    }
}
