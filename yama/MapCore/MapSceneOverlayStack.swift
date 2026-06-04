import Foundation

struct MapSceneOverlayEntry: Equatable, Sendable {
    let order: Int
    let label: String
}

func resolveMapSceneOverlayStack(
    containerState: MapSceneContainerState,
    routeDisplay: MapRouteDisplayState
) -> [MapSceneOverlayEntry] {
    var overlays: [MapSceneOverlayEntry] = [
        MapSceneOverlayEntry(order: 1, label: "Base map"),
        MapSceneOverlayEntry(order: 6, label: "Center target"),
        MapSceneOverlayEntry(order: 7, label: "Action area"),
        MapSceneOverlayEntry(order: 8, label: "Bearing box")
    ]

    if routeDisplay.displayedRoute != nil {
        overlays.insert(MapSceneOverlayEntry(order: 2, label: "Route overlay"), at: 1)
        overlays.append(MapSceneOverlayEntry(order: 9, label: "Route status"))
    }

    if containerState.showsVisibleLegend {
        overlays.append(MapSceneOverlayEntry(order: 3, label: "Legend overlay"))
    }

    if containerState.showsMapboxLogo {
        overlays.append(MapSceneOverlayEntry(order: 4, label: "Mapbox logo"))
    }

    if containerState.showsConnectionBanner {
        overlays.append(MapSceneOverlayEntry(order: 10, label: "Connection banner"))
    }

    if containerState.pendingLibraryLabel != nil || containerState.pendingFileLabel != nil || containerState.resolvedOpenLabel != nil {
        overlays.append(MapSceneOverlayEntry(order: 11, label: "Open handoff"))
    }

    if containerState.showsEmptySelectionState {
        overlays.append(MapSceneOverlayEntry(order: 12, label: "Empty state"))
    }

    return overlays.sorted { lhs, rhs in
        if lhs.order == rhs.order {
            return lhs.label < rhs.label
        }
        return lhs.order < rhs.order
    }
}
