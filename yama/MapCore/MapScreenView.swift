import SwiftUI

struct MapScreenView: View {
    let input: MapSceneInput
    let selectedOnlineRegion: NavRegion?
    let currentAllowLayering: Bool
    let onBack: () -> Void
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
        MapScreenSurfaceView(
            input: input,
            containerState: containerState,
            onStyleLoaded: onStyleLoaded
        )
        .overlay {
            MapScreenChromeView(
                input: input,
                containerState: containerState,
                onBack: onBack,
                onPresentSheet: onPresentSheet
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .ignoresSafeArea(edges: .all)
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
}

private struct MapScreenSurfaceView: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let onStyleLoaded: (String?, String?) -> Void

    var body: some View {
        ZStack {
            MapSceneRenderSurface(
                state: MapSceneRenderSurfaceState(input: input),
                height: nil,
                cornerRadius: 0,
                showsBorder: false,
                showsModeBadge: false,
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
    }
}

private struct MapScreenChromeView: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let onBack: () -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void

    var body: some View {
        ZStack {
            if containerState.showsConnectionBanner {
                MapScreenConnectionBanner()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            HStack(alignment: .top) {
                MapScreenLeadingChrome(
                    input: input,
                    containerState: containerState,
                    onBack: onBack
                )

                Spacer(minLength: 0)

                MapScreenTrailingChrome(
                    input: input,
                    containerState: containerState,
                    onPresentSheet: onPresentSheet
                )
            }
        }
    }
}

private struct MapScreenConnectionBanner: View {
    var body: some View {
        Text("Server connection issue")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.orange, in: Capsule())
            .safeAreaPadding(.top, 12)
    }
}

private struct MapScreenLeadingChrome: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                onBack()
            } label: {
                Label("Menu", systemImage: "chevron.left")
            }
            .buttonStyle(.borderedProminent)

            if containerState.showsVisibleLegend {
                VisibleLegendOverlayView(
                    visibleSourceLegends: resolveVisibleSourceLegends(
                        tileSources: input.tileSources,
                        layerGroups: input.layerGroups
                    )
                )
            }
        }
        .safeAreaPadding(.top, 12)
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MapScreenTrailingChrome: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let onPresentSheet: (MapSceneSheet?) -> Void

    var body: some View {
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
        .safeAreaPadding(.top, 12)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}
