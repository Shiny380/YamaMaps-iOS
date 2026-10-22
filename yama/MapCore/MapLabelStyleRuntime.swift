import Foundation
#if canImport(MapLibre)
import MapLibre
#endif

#if canImport(MapLibre)
/// Only changes text-field on opt-in symbol layers, preserving the rest of the style.
@MainActor
func applyMapLabelDisplay(
    to style: MLNStyle,
    originalStyleJSON: String,
    mode: MapLabelDisplayMode
) {
    guard let updates = mapLabelStyleUpdates(
        originalStyleJSON: originalStyleJSON, mode: mode
    ) else {
        NSLog("MapLabelDisplay: unable to parse original style JSON")
        return
    }

    for layerID in updates.skippedLayerIDs {
        NSLog("MapLabelDisplay: unrecognised expression for layer %@; unchanged", layerID)
    }

    for update in updates.layers {
        guard let symbol = style.layer(withIdentifier: update.layerID) as? MLNSymbolStyleLayer
        else {
            continue
        }
        symbol.text = NSExpression(mglJSONObject: update.textField)
    }
}
#endif
