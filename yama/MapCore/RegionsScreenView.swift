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

            if controller.isEntitlementsLoading {
                Text("Verifying subscription…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            if controller.selectedRegionsTab == .online, controller.hasServerConnectionIssue {
                ConnectionStatusBanner()
                    .padding(.horizontal, 16)
            }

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
        .navigationBarTitleDisplayMode(.large)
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
        Group {
            if controller.isLoadingInitial, controller.rootNavRegion == nil {
                RegionsLoadingView()
            } else if controller.rootNavRegion == nil {
                RegionsErrorView()
                    .refreshable {
                        await controller.reloadServerData()
                    }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if let currentRegion = controller.currentRegion {
                            RegionNavigationHeader(
                                title: currentRegion.name,
                                canNavigateBack: canNavigateBack,
                                onBackClick: controller.navigateBackFromCurrentRegion
                            )
                        }

                        if let currentRegion = controller.currentRegion {
                            ForEach(currentRegion.subRegions, id: \.name) { region in
                                RegionCard(
                                    region: region,
                                    isAccessPending: controller.isEntitlementsLoading,
                                    isLocked: !controller.isEntitlementsLoading && controller.isRegionLocked(region),
                                    onTap: { controller.handleRegionsOnlineRegionTap(region) },
                                    onInfoTap: { onRegionInfoSelected(region) }
                                )
                            }
                        } else {
                            ForEach(controller.regionProviders, id: \.id) { provider in
                                ProviderRegionSection(
                                    provider: provider,
                                    isRegionAccessPending: { _ in
                                        controller.isEntitlementsLoading
                                    },
                                    isRegionLocked: {
                                        !controller.isEntitlementsLoading && controller.isRegionLocked($0)
                                    },
                                    onRegionTap: { region in
                                        controller.handleRegionsRootProviderRegionTap(
                                            providerID: provider.id,
                                            region: region
                                        )
                                    },
                                    onRegionInfoTap: onRegionInfoSelected
                                )
                            }
                        }
                    }
                    .padding(16)
                }
                .background(Color(uiColor: .systemBackground))
                .tutorialTarget(.mainMenuRegionsList)
                .refreshable {
                    await controller.reloadServerData()
                }
            }
        }
    }
}

private struct RegionsLoadingView: View {
    var body: some View {
        VStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground))
    }
}

private struct RegionsErrorView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Spacer(minLength: 120)
                Text("Error loading map configuration.")
                Text("Pull down to refresh")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 120)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemBackground))
    }
}

private struct RegionNavigationHeader: View {
    let title: String
    let canNavigateBack: Bool
    let onBackClick: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if canNavigateBack {
                Button(action: onBackClick) {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }

            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .padding(.bottom, 4)
    }
}

@MainActor
private struct ProviderRegionSection: View {
    let provider: MapRegionProvider
    let isRegionAccessPending: (NavRegion) -> Bool
    let isRegionLocked: (NavRegion) -> Bool
    let onRegionTap: (NavRegion) -> Void
    let onRegionInfoTap: (NavRegion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(provider.name)
                .font(.headline)
                .foregroundStyle(.primary)
            Divider()
            ForEach(provider.navRegions, id: \.name) { region in
                RegionCard(
                    region: region,
                    isAccessPending: isRegionAccessPending(region),
                    isLocked: isRegionLocked(region),
                    onTap: { onRegionTap(region) },
                    onInfoTap: { onRegionInfoTap(region) }
                )
            }
        }
        .padding(.vertical, 12)
    }
}

@MainActor
private struct RegionCard: View {
    let region: NavRegion
    let isAccessPending: Bool
    let isLocked: Bool
    let onTap: () -> Void
    let onInfoTap: () -> Void

    private var showsInfoButton: Bool {
        region.subRegions.isEmpty && region.available
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(action: onTap) {
                HStack(spacing: 8) {
                    Text(region.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    if !region.available {
                        Text("Coming soon")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else if isLocked {
                        Label("Pro", systemImage: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
                .padding(.trailing, showsInfoButton ? 64 : 20)
                .padding(.vertical, 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!region.available)
            .frame(maxWidth: .infinity)
            .background(AppTheme.chromeSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color(uiColor: .separator).opacity(0.18), lineWidth: 1)
            }
            .opacity(isAccessPending ? 0.6 : 1)
            .accessibilityHint(isLocked ? "Requires Pro. Opens subscription options." : "")

            if showsInfoButton {
                Button(action: onInfoTap) {
                    Image(systemName: "info.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .padding(.trailing, 4)
                .accessibilityLabel("Region info")
            }
        }
        .frame(maxWidth: .infinity)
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
