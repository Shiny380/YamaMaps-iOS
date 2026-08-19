import SwiftUI

struct MapSceneLayerSheetView: View {
    let state: MapSceneLayerSheetState
    let onDismiss: () -> Void
    let onBaseMapSelected: (MapStyle) -> Void
    let onLayerVisibilityChange: (String, Bool) -> Void
    let onLayerOpacityChange: (String, Double) -> Void
    let onAllowLayeringChange: (Bool) -> Void
    let onLockedLayerTap: (LayerGroup) -> Void

    @State private var viewState: MapSceneLayerSheetState

    init(
        state: MapSceneLayerSheetState,
        onDismiss: @escaping () -> Void,
        onBaseMapSelected: @escaping (MapStyle) -> Void,
        onLayerVisibilityChange: @escaping (String, Bool) -> Void = { _, _ in },
        onLayerOpacityChange: @escaping (String, Double) -> Void = { _, _ in },
        onAllowLayeringChange: @escaping (Bool) -> Void = { _ in },
        onLockedLayerTap: @escaping (LayerGroup) -> Void = { _ in }
    ) {
        self.state = state
        self.onDismiss = onDismiss
        self.onBaseMapSelected = onBaseMapSelected
        self.onLayerVisibilityChange = onLayerVisibilityChange
        self.onLayerOpacityChange = onLayerOpacityChange
        self.onAllowLayeringChange = onAllowLayeringChange
        self.onLockedLayerTap = onLockedLayerTap
        _viewState = State(initialValue: state)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Base Maps") {
                    if viewState.baseMaps.isEmpty {
                        Text("No base maps available.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewState.baseMaps, id: \.id) { mapStyle in
                            Button {
                                onBaseMapSelected(mapStyle)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: mapStyle.id == viewState.selectedBaseMap?.id ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(.tint)
                                    Text(mapStyle.label)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(!viewState.baseMapSelectionEnabled)
                        }
                    }
                }

                Section("Layers") {
                    if viewState.layerGroups.isEmpty {
                        Text("No layers available for the current style.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewState.normalLayerGroups, id: \.id) { group in
                            layerGroupRow(group: group, useRadioIcon: false)
                        }

                        if !viewState.normalLayerGroups.isEmpty && !viewState.overlapLayerGroups.isEmpty {
                            Divider()
                        }

                        if viewState.hasOverlapLayerGroups {
                            allowLayeringControl
                        }

                        ForEach(viewState.overlapLayerGroups, id: \.id) { group in
                            layerGroupRow(group: group, useRadioIcon: !viewState.allowLayering)
                        }
                    }
                }
            }
            .navigationTitle("Layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: onDismiss)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: state) { _, newState in
            viewState = newState.mergingPresentationState(from: viewState)
        }
    }

    private var allowLayeringControl: some View {
        Button {
            let updatedAllowLayering = !viewState.allowLayering
            viewState = viewState.updatingAllowLayering(updatedAllowLayering)
            onAllowLayeringChange(updatedAllowLayering)
        } label: {
            HStack {
                Image(systemName: viewState.allowLayering ? "checkmark.square.fill" : "square")
                    .foregroundStyle(.tint)
                Text("Allow layering")
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func layerGroupRow(group: LayerGroup, useRadioIcon: Bool) -> some View {
        let isAccessible = viewState.canAccess(group)
        MapSceneLayerGroupRow(
            group: group,
            isExpanded: viewState.isExpanded(groupID: group.id) && isAccessible,
            useRadioIcon: useRadioIcon,
            isAccessible: isAccessible,
            isLocked: viewState.isLocked(group),
            onExpansionToggle: {
                guard isAccessible else {
                    onLockedLayerTap(group)
                    return
                }
                viewState = viewState.togglingExpanded(groupID: group.id)
            },
            onVisibilityChange: { isVisible in
                guard isAccessible else {
                    onLockedLayerTap(group)
                    return
                }
                viewState = viewState.updatingVisibility(groupID: group.id, isVisible: isVisible)
                onLayerVisibilityChange(group.id, isVisible)
            },
            onOpacityChange: { opacity in
                guard isAccessible else {
                    return
                }
                viewState = viewState.updatingOpacity(groupID: group.id, opacity: opacity)
                onLayerOpacityChange(group.id, opacity)
            }
        )
    }
}

private struct MapSceneLayerGroupRow: View {
    let group: LayerGroup
    let isExpanded: Bool
    let useRadioIcon: Bool
    let isAccessible: Bool
    let isLocked: Bool
    let onExpansionToggle: () -> Void
    let onVisibilityChange: (Bool) -> Void
    let onOpacityChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: onExpansionToggle) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Button {
                    onVisibilityChange(!group.visible)
                } label: {
                    HStack(spacing: 12) {
                        Text(group.label)
                            .foregroundStyle(.primary)
                        if isLocked {
                            Label("Pro", systemImage: "lock.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                        Spacer()
                        Image(systemName: symbolName)
                            .foregroundStyle(.tint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .accessibilityHint(isLocked ? "Requires Pro. Opens subscription options." : "")

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Opacity")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { group.opacity },
                            set: { onOpacityChange($0) }
                        ),
                        in: 0...1,
                        step: 0.05
                    )
                    .disabled(!isAccessible)
                }
                .padding(.leading, 28)
            }
        }
    }

    private var symbolName: String {
        if !isAccessible {
            return useRadioIcon ? "circle" : "square"
        }
        if useRadioIcon {
            return group.visible ? "largecircle.fill.circle" : "circle"
        }
        return group.visible ? "checkmark.square.fill" : "square"
    }
}
