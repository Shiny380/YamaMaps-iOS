import SwiftUI

func resolveVisibleTileSources(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup]
) -> [TileSource] {
    guard !tileSources.isEmpty, !layerGroups.isEmpty else {
        return []
    }

    let visibleLayerIDs = Set(
        layerGroups.values
            .filter(\.visible)
            .flatMap { $0.layers.map(\.id) }
    )
    guard !visibleLayerIDs.isEmpty else {
        return []
    }

    return tileSources.values
        .filter { source in
            source.layers.contains { visibleLayerIDs.contains($0.id) }
        }
        .sorted { lhs, rhs in
            lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
}

func resolveVisibleSourceLegends(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup]
) -> [TileSource] {
    resolveVisibleTileSources(tileSources: tileSources, layerGroups: layerGroups)
        .filter { $0.legend != nil }
}

func shouldShowMapboxLogo(
    tileSources: [String: TileSource],
    layerGroups: [String: LayerGroup]
) -> Bool {
    resolveVisibleTileSources(tileSources: tileSources, layerGroups: layerGroups)
        .contains { $0.provider?.compare("mapbox", options: .caseInsensitive) == .orderedSame }
}

func selectFirstVisibleLegend(_ visibleSourceLegends: [TileSource]) -> SourceLegend? {
    visibleSourceLegends.lazy.compactMap(\.legend).first
}

func parseLegendColor(_ colorValue: String) -> Color? {
    let normalized = colorValue
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "#", with: "")

    let hex: UInt64?
    switch normalized.count {
    case 6:
        hex = UInt64(normalized, radix: 16).map { 0xFF000000 | $0 }
    case 8:
        hex = UInt64(normalized, radix: 16)
    default:
        hex = nil
    }

    guard let hex else {
        return nil
    }

    let alpha = Double((hex & 0xFF000000) >> 24) / 255
    let red = Double((hex & 0x00FF0000) >> 16) / 255
    let green = Double((hex & 0x0000FF00) >> 8) / 255
    let blue = Double(hex & 0x000000FF) / 255
    return Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
}

func legendTextColor(_ backgroundColor: Color) -> Color {
    #if canImport(UIKit)
    let uiColor = UIColor(backgroundColor)
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var alpha: CGFloat = 0
    guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return .primary
    }
    let luminance = (0.299 * red) + (0.587 * green) + (0.114 * blue)
    return luminance > 0.5 ? .black : .white
    #else
    return .primary
    #endif
}
