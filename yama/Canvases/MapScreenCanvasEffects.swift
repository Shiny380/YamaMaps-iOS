import SwiftUI

struct CanvasDEMQueryContextKey: Equatable {
    let isMapReady: Bool
    let rasterDEMSourceID: String?
    let styleURLString: String?
    let styleLoadGeneration: Int
}

enum MapScreenCanvasEffectTrigger: Equatable {
    case targetChange
    case regionNavigationChange
    case activityChange
}

enum MapScreenCanvasEffectStep: Equatable {
    case stopLineTracking
    case syncCanvasInfoEditorRestoration
    case syncDrawingStatsRestoration
}

func resolveMapScreenCanvasEffectSteps(trigger: MapScreenCanvasEffectTrigger) -> [MapScreenCanvasEffectStep] {
    switch trigger {
    case .targetChange, .regionNavigationChange:
        [.stopLineTracking, .syncCanvasInfoEditorRestoration, .syncDrawingStatsRestoration]
    case .activityChange:
        [.syncCanvasInfoEditorRestoration, .syncDrawingStatsRestoration]
    }
}

func performMapScreenCanvasEffect(
    trigger: MapScreenCanvasEffectTrigger,
    stopLineTracking: () -> Void,
    syncCanvasInfoEditorRestoration: () -> Void,
    syncDrawingStatsRestoration: () -> Void
) {
    for step in resolveMapScreenCanvasEffectSteps(trigger: trigger) {
        switch step {
        case .stopLineTracking:
            stopLineTracking()
        case .syncCanvasInfoEditorRestoration:
            syncCanvasInfoEditorRestoration()
        case .syncDrawingStatsRestoration:
            syncDrawingStatsRestoration()
        }
    }
}

struct MapScreenCanvasEffectsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let selectedDrawing: MapDrawing?
    let drawingStatsDrawing: MapDrawing?
    let currentLocation: MapCurrentLocation?
    let lineTrackingEffectKey: LineTrackingEffectKey
    let selectedTarget: SelectedMapTarget?
    let regionNavigationNonce: Int
    let activityState: MapActivityState
    let demQueryContextKey: CanvasDEMQueryContextKey
    let queryElevationMeters: (GeoPoint) -> Double?
    let loadFallbackLastKnownLocation: @Sendable () async -> PoiDistanceLocationFix?

    func body(content: Content) -> some View {
        content
            .task(id: selectedDrawing) {
                coordinator.syncDrawingStatsRestoration()
                await refreshSelectedPoiDistanceDisplay()
                refreshDEMDrawingState(forceLineReload: false)
            }
            .task(id: drawingStatsDrawing) {
                refreshDrawingStatsLineElevation(forceReload: true)
            }
            .task(id: currentLocation) {
                await refreshSelectedPoiDistanceDisplay()
            }
            .task(id: lineTrackingEffectKey) {
                coordinator.syncLineTrackingEffect(currentLocation: currentLocation)
            }
            .task(id: demQueryContextKey) {
                refreshDEMDrawingState(forceLineReload: true)
            }
            .onChange(of: selectedTarget) { _, _ in
                coordinator.syncCanvasEffectsForTargetChange()
                Task {
                    await refreshSelectedPoiDistanceDisplay()
                    refreshDEMDrawingState(forceLineReload: true)
                }
            }
            .onChange(of: coordinator.presentationState.export.scope) { _, _ in
                coordinator.syncCanvasExportPresentationForScopeChange()
            }
            .onChange(of: coordinator.presentationState.export.format) { _, _ in
                coordinator.syncCanvasExportPresentationForFormatChange()
            }
            .onChange(of: regionNavigationNonce) { _, _ in
                coordinator.syncCanvasEffectsForRegionNavigationChange()
                Task {
                    await refreshSelectedPoiDistanceDisplay()
                    refreshDEMDrawingState(forceLineReload: true)
                }
            }
            .onChange(of: activityState) { _, _ in
                coordinator.syncCanvasEffectsForActivityChange()
                Task {
                    await refreshSelectedPoiDistanceDisplay()
                    refreshDEMDrawingState(forceLineReload: true)
                }
            }
    }

    private func refreshSelectedPoiDistanceDisplay() async {
        await coordinator.refreshSelectedPoiDistanceDisplay(
            currentLocation: currentLocation,
            loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
        )
    }

    private func refreshSelectedPoiElevation() {
        coordinator.refreshSelectedPoiElevation(queryElevationMeters: queryElevationMeters)
    }

    private func refreshDEMDrawingState(forceLineReload: Bool) {
        refreshSelectedPoiElevation()
        refreshDrawingStatsLineElevation(forceReload: forceLineReload)
    }

    private func refreshDrawingStatsLineElevation(forceReload: Bool) {
        coordinator.refreshDrawingStatsLineElevation(
            forceReload: forceReload,
            isMapReady: demQueryContextKey.isMapReady,
            rasterDEMSourceID: demQueryContextKey.rasterDEMSourceID,
            queryElevationMeters: queryElevationMeters
        )
    }
}

extension View {
    func mapScreenCanvasEffects(
        coordinator: MapScreenCanvasCoordinator,
        selectedDrawing: MapDrawing?,
        drawingStatsDrawing: MapDrawing?,
        currentLocation: MapCurrentLocation?,
        lineTrackingEffectKey: LineTrackingEffectKey,
        selectedTarget: SelectedMapTarget?,
        regionNavigationNonce: Int,
        activityState: MapActivityState,
        demQueryContextKey: CanvasDEMQueryContextKey,
        queryElevationMeters: @escaping (GeoPoint) -> Double?,
        loadFallbackLastKnownLocation: @escaping @Sendable () async -> PoiDistanceLocationFix?
    ) -> some View {
        modifier(
            MapScreenCanvasEffectsModifier(
                coordinator: coordinator,
                selectedDrawing: selectedDrawing,
                drawingStatsDrawing: drawingStatsDrawing,
                currentLocation: currentLocation,
                lineTrackingEffectKey: lineTrackingEffectKey,
                selectedTarget: selectedTarget,
                regionNavigationNonce: regionNavigationNonce,
                activityState: activityState,
                demQueryContextKey: demQueryContextKey,
                queryElevationMeters: queryElevationMeters,
                loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
            )
        )
    }
}
