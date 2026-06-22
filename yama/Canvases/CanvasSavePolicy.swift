import Foundation

func resolveCanvasIDForSave(
    currentCanvasID: String?,
    currentCanvasName: String?,
    requestedName: String
) -> String? {
    let normalizedRequestedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedCurrentName = currentCanvasName?.trimmingCharacters(in: .whitespacesAndNewlines)

    guard let currentCanvasID,
          let normalizedCurrentName,
          !normalizedCurrentName.isEmpty,
          normalizedCurrentName == normalizedRequestedName else {
        return nil
    }

    return currentCanvasID
}
