import Foundation
import SwiftUI

@MainActor
struct CommunityScreenView: View {
    @Bindable var model: CommunityScreenModel
    let actionDockSide: MapActionDockSide

    private var noticeBinding: Binding<Bool> {
        Binding(
            get: { model.noticeMessage != nil },
            set: { if !$0 { model.dismissNotice() } }
        )
    }

    var body: some View {
        Group {
            if model.isContextLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.signedOut {
                ContentUnavailableView(
                    "Community",
                    systemImage: "person.3",
                    description: Text("Sign in to browse community plans.")
                )
            } else {
                List {
                    Section {
                        CommunitySearchHeaderView(model: model)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listSectionSeparator(.hidden)

                        CommunityActiveFiltersView(model: model)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listSectionSeparator(.hidden)
                    }

                    if let loadErrorMessage = model.loadErrorMessage, !model.items.isEmpty {
                        Section {
                            Text(loadErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if model.isInitialLoading && model.items.isEmpty {
                        Section {
                            CommunityCenteredStateRow {
                                ProgressView()
                            }
                        }
                    } else if let loadErrorMessage = model.loadErrorMessage, model.items.isEmpty {
                        Section {
                            CommunityCenteredStateRow {
                                ContentUnavailableView(
                                    "Couldn't load community plans",
                                    systemImage: "wifi.exclamationmark",
                                    description: Text(loadErrorMessage)
                                )
                            }
                        }
                    } else if !model.hasLoadedOnce {
                        Section {
                            CommunityCenteredStateRow {
                                ProgressView()
                            }
                        }
                    } else if model.items.isEmpty {
                        Section {
                            CommunityCenteredStateRow {
                                ContentUnavailableView(
                                    "No community plans",
                                    systemImage: "person.3.sequence",
                                    description: Text(
                                        buildCommunityEmptyMessage(
                                            hasSearchQuery: !model.trimmedTitleQuery.isEmpty,
                                            hasRegionFilter: model.effectiveRegionFilter != nil
                                        )
                                    )
                                )
                            }
                        }
                    } else {
                        Section {
                            ForEach(model.items) { item in
                                CommunityPlanRowView(
                                    item: item,
                                    cachedAvatarData: { path in model.avatarData(path: path) },
                                    refreshAvatarData: { path in await model.loadAvatarData(path: path) },
                                    canSaveToLocal: canSavePublishedDocumentToLocal(
                                        slug: item.slug,
                                        ownedPublishedSlugs: model.ownedPublishedSlugs
                                    ),
                                    isActionInProgress: model.activeActionSlug == item.slug,
                                    onOpen: {
                                        model.beginOpenPublishedDocumentOnMap(slug: item.slug)
                                    },
                                    onInfo: {
                                        model.openInfoSheet(slug: item.slug)
                                    },
                                    onSaveLocal: {
                                        Task { await model.savePublishedDocumentToLocal(slug: item.slug) }
                                    },
                                    onReport: {
                                        model.showReportSheet(slug: item.slug, title: item.displayTitle)
                                    }
                                )
                                .task {
                                    await model.loadMoreIfNeeded(currentItem: item)
                                }
                            }

                            if model.isLoadingMore {
                                HStack {
                                    Spacer()
                                    ProgressView()
                                    Spacer()
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable {
                    await model.refreshList()
                }
            }
        }
        .navigationTitle("Community")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: Binding(
            get: { model.isFilterSheetPresented },
            set: { isPresented in
                if isPresented {
                    model.presentFilterSheet()
                } else {
                    model.dismissFilterSheet()
                }
            }
        )) {
            CommunityFilterSheetView(model: model)
        }
        .sheet(item: Binding(
            get: { model.infoSheetState },
            set: { _ in model.dismissInfoSheet() }
        )) { state in
            CommunityInfoSheetView(
                state: state,
                actionDockSide: actionDockSide,
                cachedAvatarData: { path in model.avatarData(path: path) },
                refreshAvatarData: { path in await model.loadAvatarData(path: path) },
                onRetry: { model.openInfoSheet(slug: state.slug) }
            )
        }
        .sheet(item: Binding(
            get: { model.reportSheetState },
            set: { _ in model.dismissReportSheet() }
        )) { _ in
            CommunityReportSheetView(model: model)
        }
        .alert("Community", isPresented: noticeBinding) {
            Button("OK", role: .cancel) {
                model.dismissNotice()
            }
        } message: {
            Text(model.noticeMessage ?? "")
        }
    }
}

private struct CommunityCenteredStateRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack {
            content()
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

private struct CommunitySearchHeaderView: View {
    @Bindable var model: CommunityScreenModel

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("Search title", text: Binding(
                    get: { model.titleQuery },
                    set: { model.updateTitleQuery($0) }
                ))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if !model.trimmedTitleQuery.isEmpty {
                    Button {
                        model.updateTitleQuery("")
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                model.presentFilterSheet()
            } label: {
                Image(systemName: model.hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .font(.title3)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Community filters")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.bar)
    }
}

private struct CommunityActiveFiltersView: View {
    @Bindable var model: CommunityScreenModel

    private var chips: [String] {
        var values: [String] = []
        if !model.trimmedTitleQuery.isEmpty {
            values.append("Search: \(model.trimmedTitleQuery)")
        }
        if let regionFilter = model.effectiveRegionFilter {
            values.append("Region: \(regionFilter.label)")
        }
        return values
    }

    var body: some View {
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chips, id: \.self) { chip in
                        Button {
                            model.presentFilterSheet()
                        } label: {
                            Label(chip, systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.thinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button("Clear") {
                        model.clearFilters()
                    }
                    .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
    }
}

private struct CommunityFilterSheetView: View {
    @Bindable var model: CommunityScreenModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Region") {
                    Toggle(
                        "Use current region",
                        isOn: Binding(
                            get: { model.useRegionFilter && model.currentRegionFilter != nil },
                            set: { model.updateUseRegionFilter($0) }
                        )
                    )
                    .disabled(model.currentRegionFilter == nil)

                    if let regionFilter = model.currentRegionFilter {
                        Text(regionFilter.label)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No active region available.")
                            .foregroundStyle(.secondary)
                    }
                }

                if model.hasActiveFilters {
                    Section {
                        Button("Clear all filters") {
                            model.clearFilters()
                        }
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        model.dismissFilterSheet()
                        dismiss()
                    }
                }
            }
        }
    }
}

enum CommunityPlanRowMenuAction: Equatable {
    case report
    case saveLocalCopy
    case info
}

func communityPlanRowMenuActions(canSaveToLocal: Bool) -> [CommunityPlanRowMenuAction] {
    if canSaveToLocal {
        return [.report, .saveLocalCopy, .info]
    }
    return [.info]
}

@MainActor
private struct CommunityPlanRowView: View {
    @Environment(\.appActiveColor) private var activeColor

    let item: CommunityListItem
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let canSaveToLocal: Bool
    let isActionInProgress: Bool
    let onOpen: () -> Void
    let onInfo: () -> Void
    let onSaveLocal: () -> Void
    let onReport: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.displayTitle)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                if !item.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(item.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                CommunityPlanAuthorIdentityView(
                    author: item.author,
                    secondaryText: formatLibraryPublishedDate(item.updatedAt),
                    cachedAvatarData: cachedAvatarData,
                    refreshAvatarData: refreshAvatarData
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isActionInProgress {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 44, height: 44)
            } else {
                Menu {
                    ForEach(communityPlanRowMenuActions(canSaveToLocal: canSaveToLocal), id: \.self) { action in
                        switch action {
                        case .report:
                            Button("Report", action: onReport)
                        case .saveLocalCopy:
                            Button("Save local copy", action: onSaveLocal)
                        case .info:
                            Button("Info", action: onInfo)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title2)
                        .foregroundStyle(activeColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 4)
        .onTapGesture {
            guard !isActionInProgress else {
                return
            }
            onOpen()
        }
        .accessibilityAddTraits(.isButton)
    }
}

@MainActor
private struct CommunityPlanAuthorIdentityView: View {
    let author: GeoJSONPublishedAuthor?
    let secondaryText: String?
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?

    private var hasProfile: Bool {
        let displayName = author?.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = author?.username?.trimmingCharacters(in: .whitespacesAndNewlines)
        return displayName?.isEmpty == false || username?.isEmpty == false
    }

    var body: some View {
        if hasProfile {
            PublishedAuthorIdentityView(
                author: author,
                secondaryText: secondaryText,
                avatarSize: 40,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
        } else {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.secondary.opacity(0.12))
                    Image(systemName: "person.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    Text("Anon User")
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 2)
                    if let secondaryText,
                       !secondaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(secondaryText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 40)
            }
        }
    }
}

@MainActor
private struct CommunityInfoSheetView: View {
    let state: CommunityInfoSheetState
    let actionDockSide: MapActionDockSide
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let onRetry: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var previewAvatarData: Data?

    var body: some View {
        NavigationStack {
            Group {
                if state.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage = state.errorMessage {
                    ContentUnavailableView(
                        "Couldn't load plan",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                } else if let detail = state.detail {
                    List {
                        Section {
                            PublishedAuthorIdentityView(
                                author: detail.author,
                                secondaryText: publishedAuthorUsername(detail.author),
                                avatarSize: 44,
                                cachedAvatarData: cachedAvatarData,
                                refreshAvatarData: refreshAvatarData,
                                onAvatarTap: { previewAvatarData = $0 }
                            )
                        }

                        Section {
                            SelectableTextView(
                                text: detail.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled plan" : detail.title,
                                font: .preferredFont(forTextStyle: .headline)
                            )
                            if !detail.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                SelectableTextView(
                                    text: detail.description,
                                    textColor: .secondaryLabel
                                )
                            }
                        }

                        Section("Details") {
                            if let size = libraryDocumentSizeString(detail.sizeBytes) {
                                CommunityMetadataRow(label: "Size", value: size)
                            }
                            if let created = formatLibraryPublishedDateTime(detail.createdAt) {
                                CommunityMetadataRow(label: "Created", value: created)
                            }
                            if let updated = formatLibraryPublishedDateTime(detail.updatedAt) {
                                CommunityMetadataRow(label: "Updated", value: updated)
                            }
                            if let visibility = detail.visibility?.rawValue.uppercased().capitalized {
                                CommunityMetadataRow(label: "Visibility", value: visibility)
                            }
                            if let moderationStatus = detail.moderationStatus?.trimmingCharacters(in: .whitespacesAndNewlines), !moderationStatus.isEmpty {
                                CommunityMetadataRow(label: "Moderation", value: moderationStatus)
                            }
                            if let reportCount = detail.reportCount {
                                CommunityMetadataRow(label: "Reports", value: String(reportCount))
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Plan info")
            .toolbar {
                ToolbarItem(placement: sheetMainActionToolbarPlacement(for: actionDockSide)) {
                    Button("Done") { dismiss() }
                }
                if state.errorMessage != nil {
                    ToolbarItem(placement: sheetAlternateActionToolbarPlacement(for: actionDockSide)) {
                        Button("Retry", action: onRetry)
                    }
                }
            }
            .fullScreenCover(
                isPresented: Binding(
                    get: { previewAvatarData != nil },
                    set: { if !$0 { previewAvatarData = nil } }
                )
            ) {
                if let previewAvatarData {
                    ProfileAvatarPreviewView(
                        data: previewAvatarData,
                        onDismiss: { self.previewAvatarData = nil }
                    )
                }
            }
        }
    }
}

private struct CommunityMetadataRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            SelectableTextView(
                text: value,
                textColor: .secondaryLabel,
                textAlignment: .right
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

private struct CommunityReportSheetView: View {
    @Bindable var model: CommunityScreenModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isDetailsFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let state = model.reportSheetState {
                    Section {
                        Picker("Reason", selection: Binding(
                            get: { model.reportSheetState?.selectedReason ?? state.selectedReason },
                            set: { model.updateReportReason($0) }
                        )) {
                            ForEach(GeoJSONPublishedReportReason.allCases, id: \.self) { reason in
                                Text(communityReportReasonLabel(reason)).tag(reason)
                            }
                        }
                        .pickerStyle(.navigationLink)
                    }

                    Section("Details") {
                        TextEditor(text: Binding(
                            get: { model.reportSheetState?.details ?? state.details },
                            set: { model.updateReportDetails($0) }
                        ))
                        .focused($isDetailsFocused)
                        .frame(minHeight: 120)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Report plan")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isDetailsFocused = false
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        model.dismissReportSheet()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.reportSheetState?.isSubmitting == true ? "Submitting..." : "Submit") {
                        Task {
                            await model.submitReport()
                            if model.reportSheetState == nil {
                                dismiss()
                            }
                        }
                    }
                    .disabled(model.reportSheetState?.isSubmitting == true)
                }
            }
        }
    }
}
