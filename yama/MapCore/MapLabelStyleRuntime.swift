import Foundation
#if canImport(MapLibre)
import MapLibre
#endif

#if canImport(MapLibre)
/// Applies name order to the currently loaded style without triggering a style reload.
/// The new native MapLibre bridge avoids iOS's restricted NSExpression functions.
/// Returns false if any opted-in layer could not be updated.
@MainActor
@discardableResult
func applyMapLabelDisplay(
    to style: MLNStyle,
    originalStyleJSON: String,
    mode: MapLabelDisplayMode,
    restoringDefault: Bool = false
) -> Bool {
    // On a freshly loaded style the native + English expressions are already
    // correct. Avoid unnecessary writes (and even parsing) for the default mode.
    if mode == .nativeEnglish && !restoringDefault {
        return true
    }

    guard let updates = mapLabelStyleUpdates(
        originalStyleJSON: originalStyleJSON, mode: mode
    ) else {
        NSLog("MapLabelDisplay: unable to parse original style JSON")
        return false
    }

    for layerID in updates.skippedLayerIDs {
        NSLog("MapLabelDisplay: unrecognised expression for layer %@; unchanged", layerID)
    }

    var succeeded = true
    for update in updates.layers {
        guard JSONSerialization.isValidJSONObject(update.textField),
              let data = try? JSONSerialization.data(withJSONObject: update.textField),
              let textJSON = String(data: data, encoding: .utf8) else {
            NSLog("MapLabelDisplay: could not encode layer %@", update.layerID)
            succeeded = false
            continue
        }

        if !style.setSymbolLayerTextFieldJSON(
            textJSON, forLayerIdentifier: update.layerID
        ) {
            NSLog("MapLabelDisplay: failed to apply label expression for %@", update.layerID)
            succeeded = false
        }
    }

    return succeeded
}
#endif
