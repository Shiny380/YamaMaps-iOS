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
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Regions")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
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
    @State private var isReorderingPins = false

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
                List {
                    if controller.currentRegion == nil && !controller.resolvedPinnedOnlineRegions.isEmpty {
                        Section {
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                spacing: 8
                            ) {
                                ForEach(controller.resolvedPinnedOnlineRegions, id: \.pin) { entry in
                                    PinnedRegionCard(
                                        region: entry.region,
                                        isLocked: !controller.isEntitlementsLoading && controller.isRegionLocked(entry.region),
                                        onTap: { controller.handlePinnedOnlineRegionTap(entry.pin) },
                                        onReorder: { isReorderingPins = true },
                                        onUnpin: { controller.unpinOnlineRegion(entry.pin) }
                                    )
                                }
                            }
                            .padding(.vertical, 4)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        } header: {
                            HStack {
                                Text("Pinned")
                                Spacer()
                                Button("Edit") { isReorderingPins = true }
                                    .font(.subheadline)
                                    .textCase(nil)
                            }
                        }
                    }
                    if let currentRegion = controller.currentRegion {
                        Section {
                            ForEach(currentRegion.subRegions, id: \.name) { region in
                                RegionRow(
                                    region: region,
                                    isAccessPending: controller.isEntitlementsLoading,
                                    isLocked: !controller.isEntitlementsLoading && controller.isRegionLocked(region),
                                    isPinned: controller.isOnlineRegionPinned(region),
                                    onTap: { controller.handleRegionsOnlineRegionTap(region) },
                                    onInfoTap: { onRegionInfoSelected(region) },
                                    onPinTap: { controller.togglePinnedOnlineRegion(region) }
                                )
                            }
                        } header: {
                            RegionNavigationHeader(
                                title: currentRegion.name,
                                canNavigateBack: canNavigateBack,
                                onBackClick: controller.navigateBackFromCurrentRegion
                            )
                        }
                    } else {
                        ForEach(controller.regionProviders, id: \.id) { provider in
                            Section(provider.name) {
                                ForEach(provider.navRegions, id: \.name) { region in
                                    RegionRow(
                                        region: region,
                                        isAccessPending: controller.isEntitlementsLoading,
                                        isLocked: !controller.isEntitlementsLoading && controller.isRegionLocked(region),
                                        isPinned: controller.isOnlineRegionPinned(region, providerID: provider.id),
                                        onTap: {
                                            controller.handleRegionsRootProviderRegionTap(
                                                providerID: provider.id,
                                                region: region
                                            )
                                        },
                                        onInfoTap: { onRegionInfoSelected(region) },
                                        onPinTap: { controller.togglePinnedOnlineRegion(region, providerID: provider.id) }
                                    )
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .tutorialTarget(.mainMenuRegionsList)
                .refreshable {
                    await controller.reloadServerData()
                }
            }
        }
        .sheet(isPresented: $isReorderingPins) {
            PinnedRegionReorderSheet(controller: controller)
                .presentationDetents([.medium, .large])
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
        List {
            ContentUnavailableView(
                "Couldn't load regions",
                systemImage: "wifi.exclamationmark",
                description: Text("Pull down to refresh")
            )
            .frame(maxWidth: .infinity, minHeight: 280)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.insetGrouped)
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
        .textCase(nil)
    }
}

@MainActor
private struct RegionRow: View {
    let region: NavRegion
    let isAccessPending: Bool
    let isLocked: Bool
    let isPinned: Bool
    let onTap: () -> Void
    let onInfoTap: () -> Void
    let onPinTap: () -> Void

    private var showsInfoButton: Bool {
        region.subRegions.isEmpty && region.available
    }

    var body: some View {
        HStack(spacing: 8) {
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
                        ProAccessBadge()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!region.available)
            .opacity(isAccessPending ? 0.6 : 1)
            .accessibilityHint(isLocked ? "Requires Pro. Opens subscription options." : "")

            if showsInfoButton {
                Button(action: onInfoTap) {
                    Image(systemName: "info.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Region info")
            }

            Button(action: onPinTap) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.title3)
                    .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                    .frame(width: 44, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isPinned ? "Unpin region" : "Pin region")
        }
        .frame(maxWidth: .infinity, minHeight: 56)
    }
}

private struct PinnedRegionCard: View {
    let region: NavRegion
    let isLocked: Bool
    let onTap: () -> Void
    let onReorder: () -> Void
    let onUnpin: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(region.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if isLocked {
                    Text("Pro")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(region.available ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: onReorder) {
                Label("Reorder pins", systemImage: "arrow.up.arrow.down")
            }
            Button(action: onUnpin) {
                Label("Unpin", systemImage: "pin.slash")
            }
        }
        .accessibilityHint("Long press to reorder or unpin")
    }
}

@MainActor
private struct PinnedRegionReorderSheet: View {
    let controller: MapShellController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(controller.resolvedPinnedOnlineRegions, id: \.pin) { entry in
                    Text(entry.region.name)
                        .font(.body)
                }
                .onMove(perform: controller.reorderPinnedOnlineRegions)
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder pins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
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
