import SwiftUI

@MainActor
struct CommunityScreenView: View {
    @Bindable var model: CommunityScreenModel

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
            } else if model.isInitialLoading && model.items.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let loadErrorMessage = model.loadErrorMessage, model.items.isEmpty {
                ContentUnavailableView(
                    "Couldn't load community plans",
                    systemImage: "wifi.exclamationmark",
                    description: Text(loadErrorMessage)
                )
            } else if !model.hasLoadedOnce {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.items.isEmpty {
                ContentUnavailableView(
                    "No community plans",
                    systemImage: "person.3.sequence",
                    description: Text(buildCommunityEmptyMessage(hasRegionFilter: model.effectiveRegionFilter != nil))
                )
            } else {
                List {
                    if let loadErrorMessage = model.loadErrorMessage {
                        Section {
                            Text(loadErrorMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        ForEach(model.items) { item in
                            CommunityPlanRowView(
                                item: item,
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
                .listStyle(.plain)
                .refreshable {
                    await model.refreshList()
                }
            }
        }
        .navigationTitle("Community")
        .searchable(
            text: Binding(
                get: { model.titleQuery },
                set: { model.updateTitleQuery($0) }
            ),
            prompt: "Search title"
        )
        .safeAreaInset(edge: .top) {
            CommunityFilterBarView(
                regionFilter: model.currentRegionFilter,
                useRegionFilter: Binding(
                    get: { model.useRegionFilter },
                    set: { model.updateUseRegionFilter($0) }
                )
            )
        }
        .sheet(item: Binding(
            get: { model.infoSheetState },
            set: { _ in model.dismissInfoSheet() }
        )) { state in
            CommunityInfoSheetView(
                state: state,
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

private struct CommunityFilterBarView: View {
    let regionFilter: CommunityRegionFilter?
    let useRegionFilter: Binding<Bool>

    var body: some View {
        if let regionFilter {
            Toggle(isOn: useRegionFilter) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use current region")
                        .font(.subheadline.weight(.medium))
                    Text(regionFilter.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.thinMaterial)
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

private struct CommunityPlanRowView: View {
    let item: CommunityListItem
    let canSaveToLocal: Bool
    let isActionInProgress: Bool
    let onOpen: () -> Void
    let onInfo: () -> Void
    let onSaveLocal: () -> Void
    let onReport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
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
                }

                Spacer(minLength: 0)

                if isActionInProgress {
                    ProgressView()
                        .controlSize(.small)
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
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let updatedAt = formatLibraryPublishedDateTime(item.updatedAt) {
                Text(updatedAt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

private struct CommunityInfoSheetView: View {
    let state: CommunityInfoSheetState
    let onRetry: () -> Void
    @Environment(\.dismiss) private var dismiss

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
                            Text(detail.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled plan" : detail.title)
                                .font(.headline)
                            if !detail.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(detail.description)
                                    .foregroundStyle(.secondary)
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if state.errorMessage != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Retry", action: onRetry)
                    }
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
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct CommunityReportSheetView: View {
    @Bindable var model: CommunityScreenModel
    @Environment(\.dismiss) private var dismiss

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
                        .frame(minHeight: 120)
                    }
                }
            }
            .navigationTitle("Report plan")
            .toolbar {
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
