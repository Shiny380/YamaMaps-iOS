import Testing
@testable import yama

struct DrawingStatsSheetStateTests {
    @Test func shouldLoadDrawingStatsLineElevationReturnsTrueForVisibleIdleLineSheet() {
        #expect(shouldLoadDrawingStatsLineElevation(openDrawingStatsSheet(drawing: lineDrawing())))
    }

    @Test func openDrawingStatsSheetStoresEditableFlag() {
        #expect(openDrawingStatsSheet(drawing: lineDrawing(), isEditable: false).isEditable == false)
        #expect(openDrawingStatsSheet(drawing: lineDrawing(), isEditable: true).isEditable == true)
    }

    @Test func openDrawingStatsSheetStoresTitleFocusIntent() {
        #expect(openDrawingStatsSheet(drawing: lineDrawing()).focusTitleOnOpen == false)
        #expect(openDrawingStatsSheet(drawing: lineDrawing(), focusTitleOnOpen: true).focusTitleOnOpen)
    }

    @Test func shouldLoadDrawingStatsLineElevationReturnsFalseForNonLineSheet() {
        #expect(
            shouldLoadDrawingStatsLineElevation(
                openDrawingStatsSheet(
                    drawing: MapDrawing(
                        id: "2",
                        featureType: .poi,
                        points: [GeoPoint(latitude: 0, longitude: 0)]
                    )
                )
            ) == false
        )
    }

    @Test func shouldLoadDrawingStatsLineElevationReturnsFalseAfterLoadingStarted() {
        let lineSheet = DrawingStatsSheetState(
            drawing: lineDrawing(),
            lineElevationState: .loading
        )

        #expect(shouldLoadDrawingStatsLineElevation(lineSheet) == false)
    }

    private func lineDrawing() -> MapDrawing {
        MapDrawing(
            id: "1",
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ]
        )
    }
}
