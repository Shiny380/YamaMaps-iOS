import Foundation

struct MapSceneOverlayEntry: Equatable, Sendable {
    let order: Int
    let label: String
}

func resolveMapSceneOverlayStack(
    input: MapSceneInput,
    containerState: MapSceneContainerState
) -> [MapSceneOverlayEntry] {
    var overlays: [MapSceneOverlayEntry] = [
        MapSceneOverlayEntry(order: 1, label: "Base map")
    ]

    if input.routeDisplay.displayedRoute != nil || input.uiState.activityState == .record || input.uiState.activityState == .createRegion {
        overlays.append(MapSceneOverlayEntry(order: 2, label: "In-map overlays"))
    }

    if input.uiState.activityState == .draw || input.uiState.activityState == .createRegion {
        overlays.append(MapSceneOverlayEntry(order: 3, label: "Gesture overlays"))
    }

    if containerState.showsVisibleLegend {
        overlays.append(MapSceneOverlayEntry(order: 4, label: "Legends"))
    }

    if containerState.showsMapboxLogo {
        overlays.append(MapSceneOverlayEntry(order: 5, label: "Mapbox logo"))
    }

    overlays.append(MapSceneOverlayEntry(order: 6, label: "Center crosshair"))

    if input.selectedTarget != nil {
        overlays.append(MapSceneOverlayEntry(order: 7, label: "Action area"))
        overlays.append(MapSceneOverlayEntry(order: 8, label: "Bearing box"))
    }

    if input.isRecordingStarted {
        overlays.append(MapSceneOverlayEntry(order: 9, label: "Recording chip"))
    }

    if input.isFreehandActive {
        overlays.append(MapSceneOverlayEntry(order: 10, label: "Freehand chip"))
    }

    if containerState.showsConnectionBanner {
        overlays.append(MapSceneOverlayEntry(order: 11, label: "Connection banner"))
    }

    if input.uiState.activeSheet == .layers {
        overlays.append(MapSceneOverlayEntry(order: 12, label: "Layers sheet"))
    }

    if containerState.pendingLibraryLabel != nil || containerState.pendingFileLabel != nil || containerState.resolvedOpenLabel != nil {
        overlays.append(MapSceneOverlayEntry(order: 13, label: "Open handoff"))
    }

    if containerState.showsEmptySelectionState {
        overlays.append(MapSceneOverlayEntry(order: 14, label: "Empty state"))
    }

    return overlays.sorted { lhs, rhs in
        if lhs.order == rhs.order {
            return lhs.label < rhs.label
        }
        return lhs.order < rhs.order
    }
}
