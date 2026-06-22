import CoreGraphics
import Testing
@testable import yama

struct DrawingUITests {
    @Test func buildSelectedDrawingPreviewStatsInsertsPoiDistanceAfterType() {
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: -36.85, longitude: 174.76)]
        )

        let stats = buildSelectedDrawingPreviewStats(
            drawing: drawing,
            selectedPoiDistanceDisplay: "120 m"
        )

        #expect(stats.map(\.label) == ["Type", "Distance", "Elevation", "Lat/Lng"])
        #expect(stats[1].value == "120 m")
    }

    @Test func shouldShowDrawingPaletteOnlyWhenDrawingAndDockCollapsed() {
        #expect(shouldShowDrawingPalette(activityState: .draw, isActionDockExpanded: false))
        #expect(!shouldShowDrawingPalette(activityState: .draw, isActionDockExpanded: true))
        #expect(!shouldShowDrawingPalette(activityState: .record, isActionDockExpanded: false))
    }

    @Test func closeDrawingPaletteReturnsToDefaultActivityForAndroidParity() {
        var activityState: MapActivityState = .draw

        closeDrawingPalette { activityState = $0 }

        #expect(activityState == .default)
    }

    @Test func drawingPaletteLayoutUsesAndroidSizedControls() {
        #expect(DrawingPaletteLayout.buttonDiameter == CGFloat(32))
        #expect(DrawingPaletteLayout.compactRowSpacing == CGFloat(4))
        #expect(DrawingPaletteLayout.regularRowSpacing == CGFloat(6))
        #expect(DrawingPaletteLayout.horizontalPadding == CGFloat(6))
        #expect(DrawingPaletteLayout.verticalPadding == CGFloat(8))
    }

    @Test func canConfirmCanvasInfoAllowsBlankDraftTitle() {
        #expect(canConfirmCanvasInfo(target: .draft, title: "   "))
    }

    @Test func canConfirmCanvasInfoBlocksBlankSavedCanvasTitle() {
        #expect(!canConfirmCanvasInfo(target: .savedCanvas(sampleSavedCanvas()), title: "   "))
    }

    @Test func hasCanvasInfoChangesTrimsWhitespaceForDraftComparisons() {
        #expect(
            !hasCanvasInfoChanges(
                target: .draft,
                currentCanvasName: " Ridge line ",
                currentCanvasNotes: " Steep climb ",
                title: "Ridge line",
                notes: "Steep climb"
            )
        )
        #expect(
            hasCanvasInfoChanges(
                target: .draft,
                currentCanvasName: "Ridge line",
                currentCanvasNotes: "Steep climb",
                title: "Ridge line revised",
                notes: "Steep climb"
            )
        )
    }

    @Test func canvasInfoConfirmLabelUsesCloseForDraftEditor() {
        #expect(
            canvasInfoConfirmLabel(
                target: .draft,
                currentCanvasName: "Canvas",
                currentCanvasNotes: "Notes",
                title: "Changed title",
                notes: "Changed notes"
            ) == "Close"
        )
    }

    @Test func canvasInfoConfirmLabelUsesCloseWhenSavedCanvasIsUnchanged() {
        let savedCanvas = sampleSavedCanvas(name: "Ridge line", notes: "Steep climb")

        #expect(
            canvasInfoConfirmLabel(
                target: .savedCanvas(savedCanvas),
                currentCanvasName: nil,
                currentCanvasNotes: "",
                title: " Ridge line ",
                notes: "Steep climb"
            ) == "Close"
        )
    }

    @Test func canvasInfoConfirmLabelUsesApplyWhenSavedCanvasIsChanged() {
        let savedCanvas = sampleSavedCanvas(name: "Ridge line", notes: "Steep climb")

        #expect(
            canvasInfoConfirmLabel(
                target: .savedCanvas(savedCanvas),
                currentCanvasName: nil,
                currentCanvasNotes: "",
                title: "Ridge line revised",
                notes: "Steep climb"
            ) == "Apply"
        )
    }

    @Test func hasCanvasInfoChangesDetectsSavedCanvasMetadataChanges() {
        let savedCanvas = sampleSavedCanvas(name: "Ridge line", notes: "Steep climb")

        #expect(
            !hasCanvasInfoChanges(
                target: .savedCanvas(savedCanvas),
                currentCanvasName: nil,
                currentCanvasNotes: "",
                title: " Ridge line ",
                notes: "Steep climb"
            )
        )
        #expect(
            hasCanvasInfoChanges(
                target: .savedCanvas(savedCanvas),
                currentCanvasName: nil,
                currentCanvasNotes: "",
                title: "Ridge line",
                notes: "Updated notes"
            )
        )
    }
}

private func sampleSavedCanvas(
    name: String = "Canvas",
    notes: String = "",
    id: String = "canvas-1"
) -> SavedCanvas {
    SavedCanvas(
        id: id,
        userID: "user-1",
        regionID: "region-1",
        info: CanvasInfo(title: name, notes: notes),
        createdAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 2,
        drawings: []
    )
}
