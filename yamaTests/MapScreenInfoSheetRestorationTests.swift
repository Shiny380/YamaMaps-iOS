import Foundation
import Testing
@testable import yama

struct MapScreenInfoSheetRestorationTests {
    @Test func restoreCanvasInfoEditorRestoresSavedCanvasTargetByIDs() {
        let savedCanvas = savedCanvas(id: "canvas-1", regionID: "region-a")

        let restored = restoreCanvasInfoEditor(
            restoreState: CanvasInfoEditorRestoreState(
                target: .savedCanvas,
                savedCanvasID: savedCanvas.id,
                savedCanvasRegionID: savedCanvas.regionID,
                title: "Edited",
                notes: "Edited notes",
                isEditable: true
            ),
            savedCanvases: [savedCanvas]
        )

        #expect(restored?.target == .savedCanvas(savedCanvas))
        #expect(restored?.title == "Edited")
        #expect(restored?.notes == "Edited notes")
    }

    @Test func restoreCanvasInfoEditorReturnsDraftStateForDraftTarget() {
        let restored = restoreCanvasInfoEditor(
            restoreState: CanvasInfoEditorRestoreState(
                target: .draft,
                savedCanvasID: nil,
                savedCanvasRegionID: nil,
                title: "Draft title",
                notes: "Draft notes",
                isEditable: true
            ),
            savedCanvases: []
        )

        #expect(restored?.target == .draft)
        #expect(restored?.title == "Draft title")
        #expect(restored?.notes == "Draft notes")
    }

    @Test func restoreRecordingInfoEditorPrefersDisplayedRouteRecording() {
        let recording = savedRecording(id: "recording-1", name: "Shown")
        let displayedSavedRoute = displayedSavedRecording(recording)

        let restored = restoreRecordingInfoEditor(
            restoreState: RecordingInfoEditorRestoreState(
                recordingID: recording.id,
                title: "Edited",
                notes: "Edited notes"
            ),
            displayedSavedRoute: displayedSavedRoute,
            savedRecordings: []
        )

        #expect(restored?.editor.savedRecording.id == recording.id)
        #expect(restored?.title == "Edited")
        #expect(restored?.notes == "Edited notes")
        #expect(restored?.statsState == .loaded(
            recordedDurationMilliseconds: displayedSavedRoute.recordedDurationMilliseconds,
            stats: displayedSavedRoute.stats,
            elevationProfile: displayedSavedRoute.elevationProfile
        ))
    }

    @Test func restoreDrawingStatsSheetRestoresEditedValuesForCurrentDrawing() {
        let drawing = lineDrawing(id: "drawing-1", name: "Old", notes: "Old notes")

        let restored = restoreDrawingStatsSheet(
            restoreState: DrawingStatsSheetRestoreState(
                drawingID: drawing.id,
                title: "Edited",
                notes: "Edited notes",
                isEditable: false
            ),
            drawings: [
                drawing.withInfo(title: "New base", notes: "New base")
            ],
            lineElevationState: .loading
        )

        #expect(restored?.drawing.id == drawing.id)
        #expect(restored?.title == "Edited")
        #expect(restored?.notes == "Edited notes")
        #expect(restored?.isEditable == false)
        #expect(restored?.lineElevationState == .loading)
    }

    @Test func restoreDrawingStatsSheetReturnsNilWhenDrawingMissing() {
        let restored = restoreDrawingStatsSheet(
            restoreState: DrawingStatsSheetRestoreState(
                drawingID: "missing",
                title: "Edited",
                notes: "Edited notes",
                isEditable: true
            ),
            drawings: [lineDrawing(id: "drawing-1")]
        )

        #expect(restored == nil)
    }

    private func savedCanvas(id: String, regionID: String) -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: "user-1",
            regionID: regionID,
            info: CanvasInfo(title: "Canvas", notes: "Notes"),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            drawings: []
        )
    }

    private func savedRecording(id: String, name: String = "Activity") -> SavedRouteRecording {
        SavedRouteRecording(
            id: id,
            name: name,
            savedAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 2,
            backingFileURL: URL(fileURLWithPath: "/tmp/\(id).gpx"),
            regionMetadata: RecordingRegionMetadata(
                regionID: "region-a",
                regionName: "Region A",
                regionSlug: "region-a",
                source: "test"
            ),
            notes: "Notes"
        )
    }

    private func displayedSavedRecording(_ recording: SavedRouteRecording) -> DisplayedSavedRecording {
        let points: [RecordedTrackPoint] = [
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1_710_000_000_000, elevationMeters: 100),
            RecordedTrackPoint(latitude: -35.99101688825, longitude: 148, timeEpochMilliseconds: 1_710_000_300_000, elevationMeters: 112)
        ]
        return DisplayedSavedRecording(
            recording: recording,
            payload: RouteDisplayPayload(recordingID: recording.id, regionID: "region-a", name: recording.name, pointCount: points.count),
            recordedDurationMilliseconds: 120_000,
            stats: calculateRecordedRouteStats(points: points, recordedDurationMilliseconds: 120_000),
            points: points
        )
    }

    private func lineDrawing(id: String, name: String = "Line", notes: String = "Notes") -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .line,
            points: [
                GeoPoint(latitude: 0, longitude: 0),
                GeoPoint(latitude: 0, longitude: 0.001)
            ],
            info: CanvasInfo(title: name, notes: notes)
        )
    }
}

private extension MapDrawing {
    func withInfo(title: String, notes: String) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: featureType,
            points: points,
            info: CanvasInfo(title: title, notes: notes)
        )
    }
}
