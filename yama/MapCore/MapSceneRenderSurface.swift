import SwiftUI
#if canImport(MapLibre)
import CoreLocation
import MapLibre
#endif

struct MapSceneRenderSurfaceState: Equatable, Sendable {
    let mode: MapSceneMode
    let styleURLString: String?
    let initialCamera: SavedMapCamera
    let offlineRegionDefinition: MapSceneOfflineRegionDefinition?
    let layerGroups: [String: LayerGroup]

    init(input: MapSceneInput) {
        self.mode = {
            switch input.selectedTarget {
            case .offline:
                return .offline
            case .online, .none:
                return .online
            }
        }()
        self.styleURLString = {
            switch input.selectedTarget {
            case .online:
                return input.onlineRegionOpenEffect?.styleSelection?.styleURI
            case .offline:
                return input.offlineRegionOpenEffect?.styleSelection.styleURI
            case nil:
                return nil
            }
        }()
        self.initialCamera = input.initialCamera
        self.offlineRegionDefinition = input.offlineRegionOpenEffect?.definition
        self.layerGroups = input.layerGroups
    }
}

struct MapSceneRenderSurface: View {
    let state: MapSceneRenderSurfaceState
    let onStyleLoaded: (String?, String?) -> Void
    let height: CGFloat?
    let cornerRadius: CGFloat
    let showsBorder: Bool
    let showsModeBadge: Bool

    init(
        state: MapSceneRenderSurfaceState,
        height: CGFloat? = 280,
        cornerRadius: CGFloat = 12,
        showsBorder: Bool = true,
        showsModeBadge: Bool = true,
        onStyleLoaded: @escaping (String?, String?) -> Void = { _, _ in }
    ) {
        self.state = state
        self.height = height
        self.cornerRadius = cornerRadius
        self.showsBorder = showsBorder
        self.showsModeBadge = showsModeBadge
        self.onStyleLoaded = onStyleLoaded
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            mapBody

            if showsModeBadge {
                Text(state.mode.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.thinMaterial, in: Capsule())
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(FixedHeightModifier(height: height))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if showsBorder {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.quaternary)
            }
        }
        .accessibilityLabel("Map render surface")
    }

    @ViewBuilder
    private var mapBody: some View {
        #if canImport(MapLibre)
        MapSceneNativeMapView(state: state, onStyleLoaded: onStyleLoaded)
        #else
        Rectangle()
            .fill(.black.opacity(0.08))
        #endif
    }
}

private struct FixedHeightModifier: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if let height {
            content.frame(height: height)
        } else {
            content
        }
    }
}

#if canImport(MapLibre)
private struct MapSceneNativeMapView: UIViewRepresentable {
    let state: MapSceneRenderSurfaceState
    let onStyleLoaded: (String?, String?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onStyleLoaded: onStyleLoaded)
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero, styleURL: resolvedStyleURL)
        mapView.delegate = context.coordinator
        context.coordinator.apply(state, to: mapView, force: true)
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        context.coordinator.onStyleLoaded = onStyleLoaded
        context.coordinator.apply(state, to: mapView, force: false)
    }

    private var resolvedStyleURL: URL? {
        guard let styleURLString = state.styleURLString else {
            return nil
        }
        return URL(string: styleURLString)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var onStyleLoaded: (String?, String?) -> Void

        private var desiredLayerGroups: [String: LayerGroup] = [:]
        private var lastAppliedStyleURLString: String?
        private var lastAppliedLayerGroups: [String: LayerGroup] = [:]
        private var lastAppliedCamera: SavedMapCamera?
        private var lastAppliedOfflineDefinition: MapSceneOfflineRegionDefinition?

        init(onStyleLoaded: @escaping (String?, String?) -> Void) {
            self.onStyleLoaded = onStyleLoaded
        }

        func apply(_ state: MapSceneRenderSurfaceState, to mapView: MLNMapView, force: Bool) {
            desiredLayerGroups = state.layerGroups

            if force || lastAppliedStyleURLString != state.styleURLString {
                mapView.styleURL = state.styleURLString.flatMap(URL.init(string:))
                lastAppliedStyleURLString = state.styleURLString
            }

            if force || lastAppliedLayerGroups != state.layerGroups {
                applyLayerSettings(layerGroups: state.layerGroups, mapView: mapView)
                lastAppliedLayerGroups = state.layerGroups
            }

            if force || lastAppliedOfflineDefinition != state.offlineRegionDefinition {
                mapView.maximumZoomLevel = state.offlineRegionDefinition?.maximumZoom ?? 22
                lastAppliedOfflineDefinition = state.offlineRegionDefinition
            }

            if force || lastAppliedCamera != state.initialCamera {
                mapView.centerCoordinate = CLLocationCoordinate2D(
                    latitude: state.initialCamera.latitude,
                    longitude: state.initialCamera.longitude
                )
                mapView.zoomLevel = state.initialCamera.zoom
                mapView.direction = state.initialCamera.bearing
                let camera = mapView.camera.copy() as? MLNMapCamera ?? MLNMapCamera()
                camera.pitch = CGFloat(state.initialCamera.pitch)
                mapView.camera = camera
                lastAppliedCamera = state.initialCamera
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            applyLayerSettings(layerGroups: desiredLayerGroups, mapView: mapView)
            lastAppliedLayerGroups = desiredLayerGroups

            let styleURI = mapView.styleURL?.absoluteString
            let styleJSON = style.styleJSON

            Task { @MainActor in
                onStyleLoaded(styleURI, styleJSON)
            }
        }
    }
}
#endif
