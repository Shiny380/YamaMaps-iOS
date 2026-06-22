import Foundation

struct DrawingStatsSheetState: Equatable, Sendable {
    let drawing: MapDrawing
    let title: String
    let notes: String
    let lineElevationState: DrawingStatsLineElevationState

    init(
        drawing: MapDrawing,
        title: String? = nil,
        notes: String? = nil,
        lineElevationState: DrawingStatsLineElevationState = .idle
    ) {
        self.drawing = drawing
        self.title = title ?? drawing.name
        self.notes = notes ?? drawing.notes
        self.lineElevationState = lineElevationState
    }
}

enum DrawingStatsLineElevationState: Equatable, Sendable {
    case idle
    case loading
    case loaded(profile: ElevationProfile, stats: DrawingLineElevationStats, partialFailureCount: Int)
    case failed(DrawingLineElevationFailureReason)
}

func openDrawingStatsSheet(drawing: MapDrawing) -> DrawingStatsSheetState {
    DrawingStatsSheetState(drawing: drawing)
}

func shouldLoadDrawingStatsLineElevation(_ sheetState: DrawingStatsSheetState?) -> Bool {
    guard let sheetState else {
        return false
    }

    return sheetState.drawing.featureType == .line && sheetState.lineElevationState == .idle
}
