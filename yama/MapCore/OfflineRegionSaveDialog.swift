import Foundation
import SwiftUI

protocol OfflineRegionTileLimitProviding {
    var maxTileCount: Int { get }
}

struct BundleOfflineRegionTileLimitProvider: OfflineRegionTileLimitProviding {
    static let infoDictionaryKey = "MAX_OFFLINE_REGION_TILE_COUNT"
    static let fallbackMaxTileCount = 5000

    private let rawValue: Any?

    init(bundle: Bundle = .main) {
        rawValue = bundle.object(forInfoDictionaryKey: Self.infoDictionaryKey)
    }

    init(rawValue: Any?) {
        self.rawValue = rawValue
    }

    var maxTileCount: Int {
        Self.parseMaxTileCount(rawValue) ?? Self.fallbackMaxTileCount
    }

    private static func parseMaxTileCount(_ rawValue: Any?) -> Int? {
        if let stringValue = rawValue as? String,
           let parsedValue = Int(stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
           parsedValue > 0 {
            return parsedValue
        }

        if let numberValue = rawValue as? NSNumber,
           numberValue.intValue > 0 {
            return numberValue.intValue
        }

        return nil
    }
}

struct OfflineRegionSaveDialogResult: Equatable, Sendable {
    let userLabel: String
    let minZoom: Double
    let maxZoom: Double
    let selectedSourceIDs: [String]
}

struct OfflineRegionSaveDialogState: Equatable, Sendable {
    static let maximumZoomLevel = 16

    let availableSources: [TileSource]
    let maxTileCount: Int
    var userLabel: String
    var minZoom: Int
    var maxZoom: Int
    var selectedSourceIDs: Set<String>
    var isSourcesExpanded: Bool
    private let selectionBounds: RegionBounds?

    init(
        selection: OfflineRegionSelection,
        startZoom: Int,
        tileSources: [String: TileSource],
        layerGroups: [String: LayerGroup],
        maxTileCount: Int = BundleOfflineRegionTileLimitProvider().maxTileCount,
        userLabel: String? = nil,
        isSourcesExpanded: Bool = false
    ) {
        self.availableSources = tileSources.values.sorted {
            $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
        }
        self.maxTileCount = maxTileCount
        self.userLabel = userLabel ?? ""
        self.minZoom = min(max(startZoom, 0), Self.maximumZoomLevel)
        self.maxZoom = Self.maximumZoomLevel
        self.selectedSourceIDs = Self.defaultSelectedSourceIDs(
            tileSources: tileSources,
            layerGroups: layerGroups
        )
        self.isSourcesExpanded = isSourcesExpanded
        self.selectionBounds = selection.bounds
    }

    var tileCountEstimate: OfflineTileCountEstimate {
        guard let selectionBounds else {
            return OfflineTileCountEstimate(tileCount: 0, isOverLimit: false)
        }

        return OfflineTileCountEstimator.estimate(
            bounds: selectionBounds,
            minZoom: minZoom,
            maxZoom: maxZoom,
            enabledSourceCount: enabledSourceCount,
            maxTileCount: maxTileCount
        )
    }

    var enabledSourceCount: Int {
        availableSources.reduce(into: 0) { partial, source in
            if selectedSourceIDs.contains(source.id) {
                partial += 1
            }
        }
    }

    var confirmEnabled: Bool {
        !tileCountEstimate.isOverLimit
    }

    var zoomRangeText: String {
        "\(minZoom) - \(maxZoom)"
    }

    var overLimitMessage: String? {
        guard tileCountEstimate.isOverLimit else {
            return nil
        }
        return "Tile count exceeds limit of \(maxTileCount)."
    }

    var selectedSources: [TileSource] {
        availableSources.filter { selectedSourceIDs.contains($0.id) }
    }

    mutating func updateUserLabel(_ userLabel: String) {
        self.userLabel = userLabel
    }

    mutating func updateMinZoom(_ minZoom: Int) {
        self.minZoom = min(max(minZoom, 0), maxZoom)
    }

    mutating func updateMaxZoom(_ maxZoom: Int) {
        self.maxZoom = min(max(maxZoom, minZoom), Self.maximumZoomLevel)
    }

    mutating func toggleSourcesExpanded() {
        isSourcesExpanded.toggle()
    }

    mutating func setSourceSelected(sourceID: String, isSelected: Bool) {
        guard availableSources.contains(where: { $0.id == sourceID }) else {
            return
        }
        if isSelected {
            selectedSourceIDs.insert(sourceID)
        } else {
            selectedSourceIDs.remove(sourceID)
        }
    }

    func saveResult() -> OfflineRegionSaveDialogResult {
        OfflineRegionSaveDialogResult(
            userLabel: userLabel,
            minZoom: Double(minZoom),
            maxZoom: Double(maxZoom),
            selectedSourceIDs: orderedSelectedSourceIDs
        )
    }

    private var orderedSelectedSourceIDs: [String] {
        availableSources
            .map(\.id)
            .filter { selectedSourceIDs.contains($0) }
    }

    private static func defaultSelectedSourceIDs(
        tileSources: [String: TileSource],
        layerGroups: [String: LayerGroup]
    ) -> Set<String> {
        Set(
            resolveDefaultSelectedSourcesForOfflineDownload(
                tileSources: tileSources,
                layerGroups: layerGroups
            )
        )
    }
}

struct OfflineRegionSaveDialogView: View {
    let state: OfflineRegionSaveDialogState
    let onBack: () -> Void
    let onDismiss: () -> Void
    let onSave: (OfflineRegionSaveDialogResult) -> Void

    @State private var viewState: OfflineRegionSaveDialogState

    init(
        state: OfflineRegionSaveDialogState,
        onBack: @escaping () -> Void = {},
        onDismiss: @escaping () -> Void,
        onSave: @escaping (OfflineRegionSaveDialogResult) -> Void
    ) {
        self.state = state
        self.onBack = onBack
        self.onDismiss = onDismiss
        self.onSave = onSave
        _viewState = State(initialValue: state)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Region") {
                    TextField("Region name", text: Binding(
                        get: { viewState.userLabel },
                        set: { viewState.updateUserLabel($0) }
                    ))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                }

                Section {
                    Button {
                        viewState.toggleSourcesExpanded()
                    } label: {
                        HStack {
                            Text("Layers")
                            Spacer()
                            Image(systemName: viewState.isSourcesExpanded ? "chevron.down" : "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    if viewState.isSourcesExpanded {
                        if viewState.availableSources.isEmpty {
                            Text("No tile sources available for the current style.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(viewState.availableSources, id: \.id) { source in
                                Toggle(
                                    source.label,
                                    isOn: Binding(
                                        get: { viewState.selectedSourceIDs.contains(source.id) },
                                        set: { viewState.setSourceSelected(sourceID: source.id, isSelected: $0) }
                                    )
                                )
                            }
                        }
                    }
                }

                Section("Zoom") {
                    LabeledContent("Range", value: viewState.zoomRangeText)

                    Stepper(value: Binding(
                        get: { viewState.minZoom },
                        set: { viewState.updateMinZoom($0) }
                    ), in: 0...viewState.maxZoom) {
                        LabeledContent("Min zoom", value: "\(viewState.minZoom)")
                    }

                    Stepper(value: Binding(
                        get: { viewState.maxZoom },
                        set: { viewState.updateMaxZoom($0) }
                    ), in: viewState.minZoom...OfflineRegionSaveDialogState.maximumZoomLevel) {
                        LabeledContent("Max zoom", value: "\(viewState.maxZoom)")
                    }
                }

                Section("Estimate") {
                    LabeledContent("Tile count", value: "~\(viewState.tileCountEstimate.tileCount)")
                    if let overLimitMessage = viewState.overLimitMessage {
                        Text(overLimitMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Save region")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Dismiss") {
                        onBack()
                        onDismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Confirm") {
                        onSave(viewState.saveResult())
                        onDismiss()
                    }
                    .disabled(!viewState.confirmEnabled)
                }
            }
        }
        .onChange(of: state) { _, newState in
            viewState = newState
        }
    }
}
