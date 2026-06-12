import SwiftUI

@MainActor
struct RegionsScreenView: View {
    let controller: MapShellController

    @State private var selectedRegionInfo: NavRegion?

    private var selectedTab: Binding<RegionsTab> {
        Binding(
            get: { controller.selectedRegionsTab },
            set: { controller.selectRegionsTab($0) }
        )
    }

    private var isShowingRegionInfo: Binding<Bool> {
        Binding(
            get: { selectedRegionInfo != nil },
            set: { isPresented in
                if !isPresented {
                    selectedRegionInfo = nil
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            RegionsTabPicker(selectedTab: selectedTab)

            switch controller.selectedRegionsTab {
            case .online:
                RegionsOnlineContentView(
                    controller: controller,
                    onRegionInfoSelected: { selectedRegionInfo = $0 }
                )
            case .offline:
                RegionsOfflineContentView(controller: controller)
            }
        }
        .navigationTitle("Regions")
        .sheet(isPresented: isShowingRegionInfo) {
            if let selectedRegionInfo {
                RegionInfoSheet(region: selectedRegionInfo)
            }
        }
    }
}

private struct RegionsTabPicker: View {
    @Binding var selectedTab: RegionsTab

    var body: some View {
        Picker("Regions", selection: $selectedTab) {
            Text("Online").tag(RegionsTab.online)
            Text("Offline").tag(RegionsTab.offline)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

@MainActor
private struct RegionsOnlineContentView: View {
    let controller: MapShellController
    let onRegionInfoSelected: (NavRegion) -> Void

    private var canNavigateBack: Bool {
        controller.regionHistory.count > 1
    }

    var body: some View {
        List {
            if canNavigateBack, let currentRegion = controller.currentRegion {
                Section {
                    Button {
                        controller.navigateBackFromCurrentRegion()
                    } label: {
                        Label(currentRegion.name, systemImage: "chevron.left")
                            .font(.headline)
                    }
                }
            }

            if controller.hasServerConnectionIssue {
                Section {
                    Text("Server connection issue detected.")
                        .foregroundStyle(.orange)
                }
            }

            if let errorMessage = controller.errorMessage,
               controller.rootNavRegion == nil {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }

            if controller.isLoadingInitial, controller.rootNavRegion == nil {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Loading regions…")
                        Spacer()
                    }
                }
            } else if controller.rootNavRegion == nil {
                Section {
                    Text("Error loading map configuration.")
                    Text("Pull down to refresh")
                        .foregroundStyle(.secondary)
                }
            } else if let currentRegion = controller.currentRegion {
                Section(currentRegion.name) {
                    ForEach(currentRegion.subRegions, id: \.name) { region in
                        RegionRow(
                            region: region,
                            onTap: { controller.handleRegionsOnlineRegionTap(region) },
                            onInfoTap: { onRegionInfoSelected(region) }
                        )
                    }
                }
            } else {
                ForEach(controller.regionProviders, id: \.id) { provider in
                    Section(provider.name) {
                        ForEach(provider.navRegions, id: \.name) { region in
                            RegionRow(
                                region: region,
                                onTap: {
                                    controller.handleRegionsRootProviderRegionTap(
                                        providerID: provider.id,
                                        region: region
                                    )
                                },
                                onInfoTap: { onRegionInfoSelected(region) }
                            )
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await controller.reloadServerData()
        }
    }
}

@MainActor
private struct RegionsOfflineContentView: View {
    let controller: MapShellController

    var body: some View {
        OfflineRegionsListView(
            regions: controller.offlineRegions,
            onRefresh: {
                await controller.refreshOfflineRegions()
            },
            onOpenRegion: { region in
                controller.openOfflineRegionFromRegions(region)
            },
            onRenameRegion: { region, requestedName in
                await controller.renameOfflineRegionFromRegions(region, requestedName: requestedName)
            },
            onDeleteRegion: { region in
                await controller.deleteOfflineRegionFromRegions(region)
            }
        )
        .task {
            await controller.refreshOfflineRegions()
        }
    }
}

private struct RegionRow: View {
    let region: NavRegion
    let onTap: () -> Void
    let onInfoTap: () -> Void

    private var rowIcon: String {
        region.subRegions.isEmpty ? "map" : "chevron.right"
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    Text(region.name)
                        .foregroundStyle(region.available ? .primary : .secondary)
                    Spacer()
                    Image(systemName: rowIcon)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!region.available)

            if region.subRegions.isEmpty && region.available {
                Button(action: onInfoTap) {
                    Image(systemName: "info.circle")
                }
                .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .opacity(region.available ? 1 : 0.6)
    }
}

private struct RegionInfoSheet: View {
    let region: NavRegion
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let description = region.info?.description {
                    Section {
                        Text(description)
                    }
                }

                if let demPrecision = region.info?.demPrecision {
                    Section("Elevation data") {
                        Text(demPrecision)
                    }
                }

                if let report = region.info?.conditionsReport {
                    Section("Conditions Report") {
                        if let name = report.name {
                            Text(name)
                                .font(.headline)
                        }
                        if let description = report.description {
                            Text(description)
                        }
                        Link(destination: URL(string: report.url)!) {
                            Label("Open report", systemImage: "arrow.up.right.square")
                        }
                    }
                }
            }
            .navigationTitle(region.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}
