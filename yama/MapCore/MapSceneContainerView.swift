import SwiftUI

struct MapSceneInput: Equatable, Sendable {
    let selectedTarget: SelectedMapTarget?
    let regionNavigationNonce: Int
    let baseMapStyles: [MapStyle]
    let hasServerConnectionIssue: Bool
    let onlineRegionOpenEffect: OnlineRegionOpenEffectState?
    let offlineRegionOpenEffect: OfflineRegionOpenEffectState?
    let routeDisplay: MapRouteDisplayState
    let pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?
    let pendingExternalOpenRequest: PendingExternalMapOpenRequest?
    let resolvedOpenAction: ResolvedMapSceneOpenAction?
    let initialCamera: SavedMapCamera
    let tileSources: [String: TileSource]
    let layerGroups: [String: LayerGroup]
    let uiState: MapSceneUIState

    init(
        selectedTarget: SelectedMapTarget?,
        regionNavigationNonce: Int,
        baseMapStyles: [MapStyle],
        hasServerConnectionIssue: Bool,
        onlineRegionOpenEffect: OnlineRegionOpenEffectState?,
        offlineRegionOpenEffect: OfflineRegionOpenEffectState?,
        routeDisplay: MapRouteDisplayState,
        pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?,
        pendingExternalOpenRequest: PendingExternalMapOpenRequest?,
        resolvedOpenAction: ResolvedMapSceneOpenAction?,
        initialCamera: SavedMapCamera,
        tileSources: [String: TileSource] = [:],
        layerGroups: [String: LayerGroup] = [:],
        uiState: MapSceneUIState = MapSceneUIState()
    ) {
        self.selectedTarget = selectedTarget
        self.regionNavigationNonce = regionNavigationNonce
        self.baseMapStyles = baseMapStyles
        self.hasServerConnectionIssue = hasServerConnectionIssue
        self.onlineRegionOpenEffect = onlineRegionOpenEffect
        self.offlineRegionOpenEffect = offlineRegionOpenEffect
        self.routeDisplay = routeDisplay
        self.pendingLibraryOpenRequest = pendingLibraryOpenRequest
        self.pendingExternalOpenRequest = pendingExternalOpenRequest
        self.resolvedOpenAction = resolvedOpenAction
        self.initialCamera = initialCamera
        self.tileSources = tileSources
        self.layerGroups = layerGroups
        self.uiState = uiState
    }
}

@MainActor
struct MapShellView: View {
    let controller: MapShellController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                shellSelectionCard
                MapSceneContainerView(
                    input: controller.sceneInput,
                    selectedOnlineRegion: controller.selectedOnlineRegion,
                    currentAllowLayering: controller.currentAllowLayering,
                    onPresentSheet: controller.presentSheet,
                    onBaseMapSelected: controller.selectBaseMapStyle,
                    onLayerVisibilityChange: controller.updateActiveLayerVisibility,
                    onLayerOpacityChange: controller.updateActiveLayerOpacity,
                    onAllowLayeringChange: controller.updateActiveAllowLayering,
                    onStyleLoaded: controller.handleActiveStyleLoaded
                )
            }
            .padding()
        }
    }

    private var shellSelectionCard: some View {
        GroupBox("Map Shell") {
            VStack(alignment: .leading, spacing: 12) {
                if controller.isLoadingInitial {
                    ProgressView("Loading map targets…")
                }

                if let errorMessage = controller.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if controller.hasServerConnectionIssue {
                    Text("Server connection issue detected.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Button("Clear selection") {
                    controller.selectTarget(nil)
                }
                .buttonStyle(.bordered)

                if controller.availableOnlineRegions.isEmpty, !controller.isLoadingInitial {
                    Text("No online regions available yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.availableOnlineRegions, id: \.id) { region in
                        Button {
                            guard let target = SelectedOnlineMapTarget(regionID: region.id) else {
                                return
                            }
                            controller.selectTarget(.online(target))
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(region.name)
                                    Text(region.id)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if controller.selectedOnlineRegion?.id == region.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MapSceneContainerView: View {
    let input: MapSceneInput
    let selectedOnlineRegion: NavRegion?
    let currentAllowLayering: Bool
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onBaseMapSelected: (MapStyle) -> Void
    let onLayerVisibilityChange: (String, Bool) -> Void
    let onLayerOpacityChange: (String, Double) -> Void
    let onAllowLayeringChange: (Bool) -> Void
    let onStyleLoaded: (String?, String?) -> Void

    private var containerState: MapSceneContainerState {
        MapSceneContainerState(
            input: input,
            selectedOnlineRegionName: selectedOnlineRegion?.name
        )
    }

    private var overlayStack: [MapSceneOverlayEntry] {
        resolveMapSceneOverlayStack(
            containerState: containerState,
            routeDisplay: input.routeDisplay
        )
    }

    private var layerSheetState: MapSceneLayerSheetState {
        MapSceneLayerSheetState(
            input: input,
            selectedOnlineRegion: selectedOnlineRegion,
            layerGroups: input.layerGroups.values.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending },
            allowLayering: currentAllowLayering
        )
    }

    private var isShowingLayerSheet: Binding<Bool> {
        Binding(
            get: { layerSheetState.isPresented },
            set: { isPresented in
                onPresentSheet(isPresented ? .layers : nil)
            }
        )
    }

    var body: some View {
        GroupBox("Map Scene") {
            VStack(alignment: .leading, spacing: 12) {
                sceneSurfaceShell
                LabeledContent("Selected target", value: selectedTargetSummary)
                if let selectedOnlineRegionName = selectedOnlineRegion?.name {
                    LabeledContent("Online region", value: selectedOnlineRegionName)
                }
                LabeledContent("Mode", value: modeLabel)
                LabeledContent("Activity", value: containerState.activityLabel)
                LabeledContent("Navigation nonce", value: String(input.regionNavigationNonce))
                LabeledContent("Base styles", value: String(input.baseMapStyles.count))
                LabeledContent(
                    "Connection banner",
                    value: input.hasServerConnectionIssue ? "Visible" : "Hidden"
                )
                LabeledContent("Initial camera", value: initialCameraLabel)
                LabeledContent("Displayed route", value: displayedRouteLabel)
                LabeledContent("Pending route", value: pendingRouteLabel)
                LabeledContent("Pending library", value: pendingLibraryLabel)
                LabeledContent("Pending file", value: pendingFileLabel)
                LabeledContent("Resolved open", value: resolvedOpenLabel)
                LabeledContent(
                    "Runtime children",
                    value: containerState.runtimeChildrenLabels.isEmpty
                        ? "None"
                        : containerState.runtimeChildrenLabels.joined(separator: ", ")
                )
                if let onlineRegionOpenEffect = input.onlineRegionOpenEffect {
                    LabeledContent("Open region", value: onlineRegionOpenEffect.activeRegionName)
                    LabeledContent("Map connected", value: onlineRegionOpenEffect.setsMapConnected ? "Yes" : "No")
                    if let styleURI = onlineRegionOpenEffect.styleSelection?.styleURI {
                        LabeledContent("Online style", value: styleURI)
                    }
                    LabeledContent("Camera action", value: cameraActionLabel(for: onlineRegionOpenEffect.cameraAction))
                }
                if let offlineRegionOpenEffect = input.offlineRegionOpenEffect {
                    LabeledContent("Offline region", value: offlineRegionOpenEffect.activeRegionName)
                    LabeledContent("Map connected", value: offlineRegionOpenEffect.setsMapConnected ? "Yes" : "No")
                    LabeledContent("Offline style", value: offlineRegionOpenEffect.styleSelection.styleURI)
                    LabeledContent("Offline camera", value: cameraActionLabel(for: offlineRegionOpenEffect.cameraAction))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var sceneSurfaceShell: some View {
        ZStack {
            MapSceneRenderSurface(
                state: MapSceneRenderSurfaceState(input: input),
                onStyleLoaded: onStyleLoaded
            )

            if containerState.showsEmptySelectionState {
                ContentUnavailableView(
                    "Choose a map",
                    systemImage: "map",
                    description: Text("Shell picks region. Scene waits.")
                )
                .padding()
            }
        }
        .overlay(alignment: .top) {
            if containerState.showsConnectionBanner {
                Text("Server connection issue")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.orange, in: Capsule())
                    .padding(.top, 12)
            }
        }
        .overlay(alignment: .topLeading) {
            if containerState.showsVisibleLegend {
                VisibleLegendOverlayView(
                    visibleSourceLegends: resolveVisibleSourceLegends(
                        tileSources: input.tileSources,
                        layerGroups: input.layerGroups
                    )
                )
                .padding(12)
            }
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 8) {
                if input.selectedTarget != nil {
                    Button("Layers") {
                        onPresentSheet(.layers)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if containerState.showsMapboxLogo {
                    MapboxLogoOverlayView()
                }
            }
            .padding(12)
        }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 6) {
                Text(containerState.modeLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(containerState.regionLabel ?? containerState.selectedTargetSummary)
                    .font(.headline)
                Text(containerState.activityLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let routeLabel = containerState.routeLabel {
                    Text("Route · \(routeLabel)")
                        .font(.caption)
                }
                if let pendingLibraryLabel = containerState.pendingLibraryLabel {
                    Text("Library · \(pendingLibraryLabel)")
                        .font(.caption)
                }
                if let pendingFileLabel = containerState.pendingFileLabel {
                    Text("File · \(pendingFileLabel)")
                        .font(.caption)
                }
                if let resolvedOpenLabel = containerState.resolvedOpenLabel {
                    Text("Open · \(resolvedOpenLabel)")
                        .font(.caption)
                }
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(12)
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: 4) {
                Text("Stack")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(overlayStack, id: \.order) { entry in
                    Text("\(entry.order). \(entry.label)")
                        .font(.caption2.monospaced())
                }
                if !containerState.runtimeChildrenLabels.isEmpty {
                    Divider()
                    ForEach(containerState.runtimeChildrenLabels, id: \.self) { label in
                        Text(label)
                            .font(.caption2)
                    }
                }
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(12)
        }
        .sheet(isPresented: isShowingLayerSheet) {
            MapSceneLayerSheetView(
                state: layerSheetState,
                onDismiss: { onPresentSheet(nil) },
                onBaseMapSelected: onBaseMapSelected,
                onLayerVisibilityChange: onLayerVisibilityChange,
                onLayerOpacityChange: onLayerOpacityChange,
                onAllowLayeringChange: onAllowLayeringChange
            )
        }
    }

    private func cameraActionLabel(for action: MapSceneCameraAction) -> String {
        switch action {
        case .none:
            "None"
        case .restore:
            "Restore saved camera"
        case .fitBounds:
            "Fit region bounds"
        }
    }

    private var initialCameraLabel: String {
        let camera = input.initialCamera
        return String(
            format: "%.4f, %.4f · z%.1f",
            camera.latitude,
            camera.longitude,
            camera.zoom
        )
    }

    private var displayedRouteLabel: String {
        input.routeDisplay.displayedRoute?.name ?? "None"
    }

    private var pendingRouteLabel: String {
        switch input.routeDisplay.pendingRequest {
        case let .awaitRecordingRegion(payload, targetRegionID):
            "Online · \(payload.name) → \(targetRegionID)"
        case let .awaitOfflineRegion(payload, _, targetOfflineRegionID):
            "Offline · \(payload.name) → \(targetOfflineRegionID)"
        case nil:
            "None"
        }
    }

    private var pendingLibraryLabel: String {
        switch input.pendingLibraryOpenRequest {
        case let .canvas(payload):
            "Canvas · \(payload.canvasName)"
        case let .recording(payload):
            "Recording · \(payload.route.name)"
        case nil:
            "None"
        }
    }

    private var pendingFileLabel: String {
        switch input.pendingExternalOpenRequest {
        case let .geoJSON(payload):
            "GeoJSON · \(payload.canvasName)"
        case let .gpx(payload):
            "GPX · \(payload.name)"
        case nil:
            "None"
        }
    }

    private var resolvedOpenLabel: String {
        switch input.resolvedOpenAction {
        case let .openCanvas(payload):
            "Canvas · \(payload.canvasName)"
        case let .openRecording(payload):
            "Recording · \(payload.route.name)"
        case let .openImportedGeoJSON(payload):
            "GeoJSON · \(payload.canvasName)"
        case let .openImportedGPX(payload):
            "GPX · \(payload.name)"
        case nil:
            "None"
        }
    }

    private var selectedTargetSummary: String {
        switch input.selectedTarget {
        case let .online(target):
            "Online · \(target.regionID)"
        case let .offline(target):
            "Offline · \(target.offlineRegionID)"
        case nil:
            "None"
        }
    }

    private var modeLabel: String {
        switch input.selectedTarget {
        case .offline:
            "Offline"
        case .online, .none:
            "Online"
        }
    }
}
