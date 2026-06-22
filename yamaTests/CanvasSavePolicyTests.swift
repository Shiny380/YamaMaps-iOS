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

    @Test func resolveCanvasIDForSaveIgnoresWhitespaceChanges() {
        #expect(
            resolveCanvasIDForSave(
                currentCanvasID: "canvas-1",
                currentCanvasName: "Field notes",
                requestedName: "  Field notes  "
            ) == "canvas-1"
        )
    }

    @Test func resolveCanvasIDForSaveReturnsNilWhenNameChanges() {
        #expect(
            resolveCanvasIDForSave(
                currentCanvasID: "canvas-1",
                currentCanvasName: "Field notes",
                requestedName: "Field notes copy"
            ) == nil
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
