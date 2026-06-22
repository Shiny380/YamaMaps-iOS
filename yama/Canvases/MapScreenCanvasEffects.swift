import SwiftUI

struct MapScreenCanvasEffectsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let selectedDrawingID: String?
    let currentLocation: MapCurrentLocation?
    let lineTrackingEffectKey: LineTrackingEffectKey
    let selectedTarget: SelectedMapTarget?
    let regionNavigationNonce: Int
    let activityState: MapActivityState
    let loadFallbackLastKnownLocation: @Sendable () async -> PoiDistanceLocationFix?

    func body(content: Content) -> some View {
        content
            .task(id: selectedDrawingID) {
                await refreshSelectedPoiDistanceDisplay()
            }
            .task(id: currentLocation) {
                await refreshSelectedPoiDistanceDisplay()
            }
            .task(id: lineTrackingEffectKey) {
                coordinator.syncLineTrackingEffect(currentLocation: currentLocation)
            }
            .onChange(of: selectedTarget) { _, _ in
                coordinator.syncCanvasEffectsForTargetChange()
                Task {
                    await refreshSelectedPoiDistanceDisplay()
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
                }
            }
            .onChange(of: activityState) { _, _ in
                coordinator.syncCanvasEffectsForActivityChange()
                Task {
                    await refreshSelectedPoiDistanceDisplay()
                }
            }
    }

    private func refreshSelectedPoiDistanceDisplay() async {
        await coordinator.refreshSelectedPoiDistanceDisplay(
            currentLocation: currentLocation,
            loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
        )
    }
}

extension View {
    func mapScreenCanvasEffects(
        coordinator: MapScreenCanvasCoordinator,
        selectedDrawingID: String?,
        currentLocation: MapCurrentLocation?,
        lineTrackingEffectKey: LineTrackingEffectKey,
        selectedTarget: SelectedMapTarget?,
        regionNavigationNonce: Int,
        activityState: MapActivityState,
        loadFallbackLastKnownLocation: @escaping @Sendable () async -> PoiDistanceLocationFix?
    ) -> some View {
        modifier(
            MapScreenCanvasEffectsModifier(
                coordinator: coordinator,
                selectedDrawingID: selectedDrawingID,
                currentLocation: currentLocation,
                lineTrackingEffectKey: lineTrackingEffectKey,
                selectedTarget: selectedTarget,
                regionNavigationNonce: regionNavigationNonce,
                activityState: activityState,
                loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
            )
        )
    }
}
