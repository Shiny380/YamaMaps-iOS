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

    @Test func shouldShowBrowseSelectedDrawingPaletteOnlyInDefaultModeWithVisibleCanvasAndSelection() {
        let drawing = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [GeoPoint(latitude: -36.85, longitude: 174.76), GeoPoint(latitude: -36.84, longitude: 174.77)]
        )

        #expect(
            shouldShowBrowseSelectedDrawingPalette(
                activityState: .default,
                isActionDockExpanded: false,
                isDrawingCanvasVisible: true,
                selectedDrawing: drawing
            )
        )
        #expect(
            !shouldShowBrowseSelectedDrawingPalette(
                activityState: .draw,
                isActionDockExpanded: false,
                isDrawingCanvasVisible: true,
                selectedDrawing: drawing
            )
        )
        #expect(
            !shouldShowBrowseSelectedDrawingPalette(
                activityState: .default,
                isActionDockExpanded: true,
                isDrawingCanvasVisible: true,
                selectedDrawing: drawing
            )
        )
        #expect(
            !shouldShowBrowseSelectedDrawingPalette(
                activityState: .default,
                isActionDockExpanded: false,
                isDrawingCanvasVisible: false,
                selectedDrawing: drawing
            )
        )
        #expect(
            !shouldShowBrowseSelectedDrawingPalette(
                activityState: .default,
                isActionDockExpanded: false,
                isDrawingCanvasVisible: true,
                selectedDrawing: nil
            )
        )
    }

    @Test func buildBrowseSelectedDrawingPreviewStatsMatchesAndroidCompactContent() {
        let line = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [GeoPoint(latitude: -36.85, longitude: 174.76), GeoPoint(latitude: -36.84, longitude: 174.77)]
        )
        let poi = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            points: [GeoPoint(latitude: -36.85, longitude: 174.76)]
        )

        #expect(buildBrowseSelectedDrawingPreviewStats(drawing: line, selectedPoiDistanceDisplay: nil).map(\.label) == ["Distance"])
        #expect(buildBrowseSelectedDrawingPreviewStats(drawing: poi, selectedPoiDistanceDisplay: "120 m").map(\.label) == ["Distance"])
    }

    @Test func selectedDrawingNotesPreviewTrimsEmptyValues() {
        #expect(selectedDrawingNotesPreview("  ridge notes  ") == "ridge notes")
        #expect(selectedDrawingNotesPreview("   ") == nil)
    }

    @Test func browseSelectedDrawingActionLayoutUsesLooserCompactSpacing() {
        #expect(browseSelectedDrawingActionSpacing() == 12)
        #expect(browseSelectedDrawingActionVerticalPadding() == 2)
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
        #expect(DrawingPaletteLayout.wideToolsMinWidth == CGFloat(292))
        #expect(DrawingPaletteLayout.overflowToggleAndCloseWidth == CGFloat(68))
    }

    @Test func buildDrawingPaletteToolRowsMatchesAndroidCompactAndWideLayouts() {
        #expect(buildDrawingPaletteToolRows(isWideLayout: true) == [DrawingToolMode.allCasesForPalette])
        #expect(buildDrawingPaletteToolRows(isWideLayout: false) == [[.hand, .poi, .line, .polygon], [.rectangle, .ellipse, .eraser]])
    }

    @Test func buildDrawingPaletteActionLayoutKeepsCloseTrailingWhenAllActionsFit() {
        let layout = buildDrawingPaletteActionLayout(
            width: 320,
            actionSpecs: samplePaletteActionSpecs()
        )

        #expect(layout.primaryActions.map(\.kind) == [.undo, .redo, .deleteSelectedDrawing, .save, .export, .openCanvasPicker, .openCanvasInfo])
        #expect(layout.secondaryActions.isEmpty)
        #expect(layout.closeAction.kind == .close)
        #expect(layout.showOverflowToggle == false)
    }

    @Test func buildDrawingPaletteActionLayoutMovesExtraActionsIntoOverflowWhenNarrow() {
        let layout = buildDrawingPaletteActionLayout(
            width: 180,
            actionSpecs: samplePaletteActionSpecs()
        )

        #expect(layout.primaryActions.map(\.kind) == [.undo, .redo, .deleteSelectedDrawing])
        #expect(layout.secondaryActions.map(\.kind) == [.save, .export, .openCanvasPicker, .openCanvasInfo])
        #expect(layout.closeAction.kind == .close)
        #expect(layout.showOverflowToggle)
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

    @Test func rebaseSavedCanvasInfoDraftUpdatesPristineDraft() {
        let previous = sampleSavedCanvas(name: "Old title", notes: "Old notes")
        let updated = sampleSavedCanvas(name: "New title", notes: "New notes")

        let rebased = rebaseSavedCanvasInfoDraft(
            previousCanvas: previous,
            updatedCanvas: updated,
            title: "Old title",
            notes: "Old notes"
        )

        #expect(rebased == CanvasInfoDraftValues(title: "New title", notes: "New notes"))
    }

    @Test func rebaseSavedCanvasInfoDraftPreservesUserEdits() {
        let previous = sampleSavedCanvas(name: "Old title", notes: "Old notes")
        let updated = sampleSavedCanvas(name: "Cloud title", notes: "Cloud notes")

        let rebased = rebaseSavedCanvasInfoDraft(
            previousCanvas: previous,
            updatedCanvas: updated,
            title: "My edit",
            notes: "My unsaved notes"
        )

        #expect(rebased == CanvasInfoDraftValues(title: "My edit", notes: "My unsaved notes"))
    }

    @Test func rebaseSavedCanvasInfoDraftUsesExistingWhitespaceNormalization() {
        let previous = sampleSavedCanvas(name: "Old title", notes: "Old notes")
        let updated = sampleSavedCanvas(name: "New title", notes: "New notes")

        let rebased = rebaseSavedCanvasInfoDraft(
            previousCanvas: previous,
            updatedCanvas: updated,
            title: "  Old title  ",
            notes: "  Old notes  "
        )

        #expect(rebased == CanvasInfoDraftValues(title: "New title", notes: "New notes"))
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

    @Test func canvasDialogCopyMatchesAndroid() {
        #expect(canvasPickerOpenWIPLabel() == "Open current WIP")
        #expect(canvasPickerEmptyMessage() == "No saved canvases for this region yet.")
        #expect(canvasSaveDialogTitle() == "Save canvas")
        #expect(canvasSaveDialogSupportingText() == "A name is required.")
        #expect(defaultCanvasCopyName("  Field notes  ") == "Field notes - Copy")
        #expect(canvasInfoTitleFieldLabel() == "Title")
        #expect(canvasInfoRequiredTitleMessage() == "Title is required for saved canvases.")
    }

    @Test func buildCanvasInfoStatsMatchesAndroidSummaryContent() {
        let drawings = [
            MapDrawing(id: "poi-1", featureType: .poi, points: [GeoPoint(latitude: -36.85, longitude: 174.76)]),
            MapDrawing(id: "line-1", featureType: .line, points: [GeoPoint(latitude: -36.85, longitude: 174.76), GeoPoint(latitude: -36.84, longitude: 174.77)]),
            MapDrawing(id: "line-2", featureType: .line, points: [GeoPoint(latitude: -36.84, longitude: 174.77), GeoPoint(latitude: -36.83, longitude: 174.78)])
        ]

        #expect(buildCanvasInfoStats(drawings: drawings) == [
            CanvasInfoStatItem(label: "POI", value: "1"),
            CanvasInfoStatItem(label: "Line", value: "2"),
            CanvasInfoStatItem(label: "Total drawings", value: "3")
        ])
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

private func samplePaletteActionSpecs() -> [DrawingPaletteActionSpec] {
    [
        DrawingPaletteActionSpec(kind: .undo, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .redo, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .deleteSelectedDrawing, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .save, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .export, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .openCanvasPicker, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .openCanvasInfo, isEnabled: true, action: {}),
        DrawingPaletteActionSpec(kind: .close, isEnabled: true, action: {})
    ]
}
