import SwiftUI

@MainActor
struct RegionsScreenView: View {
    let controller: MapShellController
    let onRefreshAnnouncements: @MainActor () async -> Void

    @State private var selectedRegionInfo: NavRegion?

    init(
        controller: MapShellController,
        onRefreshAnnouncements: @MainActor @escaping () async -> Void = {}
    ) {
        self.controller = controller
        self.onRefreshAnnouncements = onRefreshAnnouncements
    }

    private func refreshOnlineRegions() async {
        await controller.reloadServerData()
        await onRefreshAnnouncements()
    }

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
                    onRegionInfoSelected: { selectedRegionInfo = $0 },
                    onRefresh: refreshOnlineRegions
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
    let onRefresh: @MainActor () async -> Void
    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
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
                    .refreshable { await onRefresh() }
            } else if let currentRegion = controller.currentRegion {
                List {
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
                            title: currentRegion.formattedDisplayLabel(
                                preferences: RegionDisplayPreferences(nameMode: regionNameMode, showFlags: showRegionFlags)
                            ),
                            canNavigateBack: canNavigateBack,
                            onBackClick: controller.navigateBackFromCurrentRegion
                        )
                    }
                }
                .listStyle(.insetGrouped)
                .tutorialTarget(.mainMenuRegionsList)
                .refreshable { await onRefresh() }
            } else {
                rootRegionsScrollView
            }
        }
        .sheet(isPresented: $isReorderingPins) {
            PinnedRegionReorderSheet(controller: controller)
                .presentationDetents([.medium, .large])
        }
    }

    // Keep the pinned grid outside List: List + LazyVGrid misroutes native
    // context-menu actions to a different pinned card on some iOS versions.
    private var rootRegionsScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if !controller.resolvedPinnedOnlineRegions.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Pinned")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                            Spacer()
                            Button("Edit") { isReorderingPins = true }
                                .font(.subheadline)
                        }
                        .padding(.horizontal, 16)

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
                    }
                }

                ForEach(controller.regionProviders, id: \.id) { provider in
                    RootRegionProviderSection(
                        provider: provider,
                        controller: controller,
                        onRegionInfoSelected: onRegionInfoSelected
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .tutorialTarget(.mainMenuRegionsList)
        .refreshable { await onRefresh() }
    }

}


@MainActor
private struct RootRegionProviderSection: View {
    let provider: MapRegionProvider
    let controller: MapShellController
    let onRegionInfoSelected: (NavRegion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(provider.name)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                ForEach(provider.navRegions.indices, id: \.self) { index in
                    let region = provider.navRegions[index]
                    RegionRow(
                        region: region,
                        isAccessPending: controller.isEntitlementsLoading,
                        isLocked: !controller.isEntitlementsLoading && controller.isRegionLocked(region),
                        isPinned: controller.isOnlineRegionPinned(region, providerID: provider.id),
                        onTap: {
                            controller.handleRegionsRootProviderRegionTap(providerID: provider.id, region: region)
                        },
                        onInfoTap: { onRegionInfoSelected(region) },
                        onPinTap: { controller.togglePinnedOnlineRegion(region, providerID: provider.id) }
                    )
                    .padding(.leading, 16)
                    .padding(.trailing, 8)

                    if index < provider.navRegions.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12)
            )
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
    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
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
                    Text(region.formattedDisplayLabel(
                        preferences: RegionDisplayPreferences(nameMode: regionNameMode, showFlags: showRegionFlags)
                    ))
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if !region.subRegions.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }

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

            if region.available {
                Button(action: onPinTap) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 15))
                        .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 44, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isPinned ? "Unpin region" : "Pin region")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56)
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
    @AppStorage(MapUIPreferencesStore.regionNameModeKey) private var regionNameMode: RegionNameDisplayMode = .nativeEnglish
    @AppStorage(MapUIPreferencesStore.regionShowFlagsKey) private var showRegionFlags = true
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
            .navigationTitle(region.formattedDisplayLabel(
                preferences: RegionDisplayPreferences(nameMode: regionNameMode, showFlags: showRegionFlags)
            ))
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
