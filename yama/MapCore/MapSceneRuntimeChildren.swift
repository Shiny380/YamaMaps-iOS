import Foundation

enum MapSceneRuntimeChildKind: String, Equatable, Sendable {
    case drawingOverlay
    case displayedRouteOverlay
    case activeRecordingOverlay
    case downloadSelector
    case drawingGestureOverlay
    case downloadGestureOverlay
    case visibleLegends
    case mapboxLogo
    case layerSheet
}

struct MapSceneRuntimeChild: Equatable, Sendable {
    let kind: MapSceneRuntimeChildKind
    let label: String
}

func resolveMapSceneRuntimeChildren(input: MapSceneInput) -> [MapSceneRuntimeChild] {
    var children: [MapSceneRuntimeChild] = []

    if input.uiState.isDrawingCanvasVisible {
        children.append(MapSceneRuntimeChild(kind: .drawingOverlay, label: "Drawing overlay"))
    }

    if input.routeDisplay.displayedRoute != nil, input.uiState.isDisplayedRouteVisible {
        children.append(MapSceneRuntimeChild(kind: .displayedRouteOverlay, label: "Displayed route"))
    }

    if input.uiState.activityState == .record {
        children.append(MapSceneRuntimeChild(kind: .activeRecordingOverlay, label: "Active recording"))
    }

    if input.selectedTarget?.kind == .online, input.uiState.activityState == .createRegion {
        children.append(MapSceneRuntimeChild(kind: .downloadSelector, label: "Download selector"))
        children.append(MapSceneRuntimeChild(kind: .downloadGestureOverlay, label: "Download gestures"))
    }

    if input.uiState.activityState == .draw, input.uiState.isDrawingCanvasVisible {
        children.append(MapSceneRuntimeChild(kind: .drawingGestureOverlay, label: "Drawing gestures"))
    }

    if !resolveVisibleSourceLegends(tileSources: input.tileSources, layerGroups: input.layerGroups).isEmpty {
        children.append(MapSceneRuntimeChild(kind: .visibleLegends, label: "Visible legends"))
    }

    if shouldShowMapboxLogo(tileSources: input.tileSources, layerGroups: input.layerGroups) {
        children.append(MapSceneRuntimeChild(kind: .mapboxLogo, label: "Mapbox logo"))
    }

    if input.uiState.activeSheet == .layers {
        children.append(MapSceneRuntimeChild(kind: .layerSheet, label: "Layer sheet"))
    }

    return children
}
