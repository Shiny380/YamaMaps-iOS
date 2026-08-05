import Foundation

struct DrawingStatsSheetState: Equatable, Sendable {
    let drawing: MapDrawing
    var title: String
    var notes: String
    let isEditable: Bool
    let focusTitleOnOpen: Bool
    let lineElevationState: DrawingStatsLineElevationState

    init(
        drawing: MapDrawing,
        title: String? = nil,
        notes: String? = nil,
        isEditable: Bool = true,
        focusTitleOnOpen: Bool = false,
        lineElevationState: DrawingStatsLineElevationState = .idle
    ) {
        self.drawing = drawing
        self.title = title ?? drawing.name
        self.notes = notes ?? drawing.notes
        self.isEditable = isEditable
        self.focusTitleOnOpen = focusTitleOnOpen
        self.lineElevationState = lineElevationState
    }
}

enum DrawingStatsLineElevationState: Equatable, Sendable {
    case idle
    case loading
    case loaded(profile: ElevationProfile, stats: DrawingLineElevationStats, partialFailureCount: Int)
    case failed(DrawingLineElevationFailureReason)
}

func openDrawingStatsSheet(
    drawing: MapDrawing,
    isEditable: Bool = true,
    focusTitleOnOpen: Bool = false
) -> DrawingStatsSheetState {
    DrawingStatsSheetState(
        drawing: drawing,
        isEditable: isEditable,
        focusTitleOnOpen: focusTitleOnOpen
    )
}

func shouldLoadDrawingStatsLineElevation(_ sheetState: DrawingStatsSheetState?) -> Bool {
    guard let sheetState else {
        return false
    }

    return sheetState.drawing.featureType == .line && sheetState.lineElevationState == .idle
}
