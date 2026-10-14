import Testing
@testable import yama

@MainActor
struct CanvasSavePolicyTests {
    @Test func resolveCanvasIDForSaveReturnsExistingIDWhenNameIsUnchanged() {
        #expect(
            resolveCanvasIDForSave(
                currentCanvasID: "canvas-1",
                currentCanvasName: "Field notes",
                requestedName: "Field notes"
            ) == "canvas-1"
        )
    }

    @Test func resolveCanvasIDForSaveReturnsExistingIDWhenNameChanges() {
        #expect(
            resolveCanvasIDForSave(
                currentCanvasID: "canvas-1",
                currentCanvasName: "Field notes",
                requestedName: "Renamed field notes"
            ) == "canvas-1"
        )
    }

    @Test func resolveCanvasIDForSaveReturnsNilWhenThereIsNoExistingCanvas() {
        #expect(
            resolveCanvasIDForSave(
                currentCanvasID: nil,
                currentCanvasName: nil,
                requestedName: "New canvas"
            ) == nil
        )
    }
}
