import Foundation

func resolveCanvasIDForSave(
    currentCanvasID: String?,
    currentCanvasName _: String?,
    requestedName _: String
) -> String? {
    // Renaming edits the current plan. Creating a copy is an explicit save intent.
    guard let currentCanvasID,
          !currentCanvasID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
    }
    return currentCanvasID
}
