import Foundation

struct LayerGroupOverride: Equatable, Sendable, Codable {
    let visible: Bool?
    let opacity: Double?

    init(visible: Bool? = nil, opacity: Double? = nil) {
        self.visible = visible
        self.opacity = opacity
    }
}

func mergeLayerGroupOverrides(
    parsedLayerGroups: [String: LayerGroup],
    overrides: [String: LayerGroupOverride]
) -> [String: LayerGroup] {
    guard !parsedLayerGroups.isEmpty, !overrides.isEmpty else {
        return parsedLayerGroups
    }

    return parsedLayerGroups.mapValues { group in
        guard let override = overrides[group.id] else {
            return group
        }

        return LayerGroup(
            id: group.id,
            label: group.label,
            isRaster: group.isRaster,
            layers: group.layers,
            visible: override.visible ?? group.visible,
            opacity: override.opacity ?? group.opacity,
            avoidOverlap: group.avoidOverlap
        )
    }
}
