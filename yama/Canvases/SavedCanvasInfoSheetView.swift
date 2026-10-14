import SwiftUI

/// Reusable information sheet for draft, cloud-only, and persisted plans.
enum SavedCanvasPublishSectionState {
    case unavailable
    case loading
    case ready
    case error
}

struct CanvasInfoSheetCloudNotice {
    let message: String
    let actionTitle: String?
    let action: (() async -> Void)?
}

struct CanvasInfoSheetAvailability {
    let cloudNotice: CanvasInfoSheetCloudNotice?
    let publishUnavailableMessage: String?

    init(
        cloudNotice: CanvasInfoSheetCloudNotice? = nil,
        publishUnavailableMessage: String? = nil
    ) {
        self.cloudNotice = cloudNotice
        self.publishUnavailableMessage = publishUnavailableMessage
    }
}

@MainActor
struct CanvasInfoSheetView: View {
    let canvas: () -> SavedCanvas
    @Binding var title: String
    @Binding var notes: String
    let requiresNonBlankTitle: Bool
    var infoHasChanges: Bool? = nil
    var infoConfirmLabel: String? = nil
    let stats: [CanvasInfoStatItem]
    var isEditable = true
    var sharingContext: GeoJSONDocumentSharingContext? = nil
    var sharingDataSource: (any GeoJSONSharingDataSource)? = nil
    var currentUserHasActivePro = false
    var onSharingProFeatureRequired: (GeoJSONSharingProFeature) -> Void = { _ in }
    var onLeftSharedPlan: () async -> Void = {}
    var onCreateCopy: ((_ name: String, _ enableSync: Bool) -> Void)? = nil
    var onSaveSharedCopy: (() async -> Void)? = nil
    let onCancel: () -> Void
    let onDismiss: () -> Void
    let onApplyChanges: () async throws -> Void
    let onEnableSyncRequested: (SavedCanvas) async -> SavedCanvas?
    let onDisableSyncRequested: (SavedCanvas) async -> SavedCanvas?
    let onRetrySyncRequested: (SavedCanvas) async -> SavedCanvas?
    let onResolveSyncRequested: (SavedCanvas) -> Void
    let onRefreshPublishState: (SavedCanvas) async throws -> SavedCanvas
    let onPublishRequested: (SavedCanvas, GeoJSONPublishUpsertRequest) async throws -> SavedCanvas
    let onPatchPublishMetadata: (SavedCanvas, GeoJSONPublishMetadataPatchRequest) async throws -> SavedCanvas
    let onRebuildPublishedSnapshot: (SavedCanvas) async throws -> SavedCanvas
    let onUnpublishRequested: (SavedCanvas) async throws -> SavedCanvas
    let availability: CanvasInfoSheetAvailability
    var showsPublishedAuthor = false
    var publishedAuthor: GeoJSONPublishedAuthor? = nil
    var cachedAvatarData: @MainActor @Sendable (String?) -> Data? = { _ in nil }
    var refreshAvatarData: @MainActor @Sendable (String) async -> Data? = { _ in nil }

    @State private var publishSectionState: SavedCanvasPublishSectionState = .ready
    @State private var activePublishAction: SavedCanvasPublishAction?
    @State private var activeSyncAction: SavedCanvasSyncAction?
    @State private var publishErrorMessage: String?
    @State private var isPresentingDisableSyncConfirmation = false
    @State private var isPresentingPublishDialog = false
    @State private var isPresentingCopyDialog = false
    @State private var isEditingPublishMetadata = false
    @State private var editablePublishedTitle = ""
    @State private var editablePublishedDescription = ""
    @State private var editablePublishedVisibility: GeoJSONPublishedVisibility = .public
    @State private var isApplyingInfoChanges = false
    @State private var infoSaveErrorMessage: String?
    @FocusState private var canvasInfoFocusedField: CanvasInfoDetailsField?
    @FocusState private var publishMetadataFocusedField: SavedCanvasPublishedMetadataField?

    private var currentCanvas: SavedCanvas {
        canvas()
    }

    private var isTitleMissing: Bool {
        requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasChanges: Bool {
        if let infoHasChanges {
            return infoHasChanges
        }
        return isEditable && (
            currentCanvas.name.trimmingCharacters(in: .whitespacesAndNewlines) != title.trimmingCharacters(in: .whitespacesAndNewlines) ||
                currentCanvas.notes.trimmingCharacters(in: .whitespacesAndNewlines) != notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var resolvedInfoConfirmLabel: String {
        infoConfirmLabel ?? "Apply"
    }

    private var publishStatusMessage: String? {
        switch publishSectionState {
        case .unavailable:
            return "Enable private sync before publishing this plan."
        case .loading:
            return "Loading publish status..."
        case .ready:
            return nil
        case .error:
            return publishErrorMessage ?? "Couldn't load publish status right now."
        }
    }

    private var syncState: LibraryCanvasSyncUIState {
        buildLibraryCanvasSyncUIState(canvas: currentCanvas)
    }

    private var canManagePublish: Bool {
        currentCanvas.syncEnabled && currentCanvas.canManageCloudPublication
    }

    private var disableSyncDialogCopy: DestructiveActionDialogCopy {
        buildSavedCanvasDisableSyncDialogCopy(canvas: currentCanvas)
    }

    var body: some View {
        NavigationStack {
            Form {
                if showsPublishedAuthor {
                    Section {
                        PublishedAuthorIdentityView(
                            author: publishedAuthor,
                            secondaryText: publishedAuthorUsername(publishedAuthor),
                            avatarSize: 44,
                            cachedAvatarData: cachedAvatarData,
                            refreshAvatarData: refreshAvatarData
                        )
                    }
                }

                CanvasInfoDetailsSectionView(
                    title: $title,
                    notes: $notes,
                    requiresNonBlankTitle: requiresNonBlankTitle,
                    isEditable: isEditable,
                    focusedField: $canvasInfoFocusedField
                )

                CanvasInfoStatsSectionView(stats: stats)

                if onCreateCopy != nil {
                    Section("Actions") {
                        Button {
                            isPresentingCopyDialog = true
                        } label: {
                            Label("Create Copy", systemImage: "doc.on.doc")
                        }
                        .disabled(!currentCanvas.canCopyOrExportCloudDocument)
                    }
                }

                if let cloudNotice = availability.cloudNotice {
                    Section("Cloud") {
                        Text(cloudNotice.message)
                            .foregroundStyle(.secondary)
                        if let action = cloudNotice.action,
                           let actionTitle = cloudNotice.actionTitle {
                            Button(actionTitle) {
                                Task { await action() }
                            }
                        }
                    }
                } else {
                    SavedCanvasSyncSectionView(
                        savedCanvas: currentCanvas,
                        syncState: syncState,
                        activeAction: activeSyncAction,
                        onEnableSyncRequested: { runSyncAction(.enable) { await onEnableSyncRequested(currentCanvas) } },
                        onDisableSyncRequested: { isPresentingDisableSyncConfirmation = true },
                        onRetrySyncRequested: { runSyncAction(.retry) { await onRetrySyncRequested(currentCanvas) } },
                        onResolveSyncRequested: { onResolveSyncRequested(currentCanvas) }
                    )
                }

                if currentCanvas.isLinkOnlyCloudAccess {
                    Section("Sharing") {
                        if let owner = currentCanvas.cloud.owner {
                            GeoJSONOwnerIdentityRow(
                                owner: owner,
                                cachedAvatarData: cachedAvatarData,
                                refreshAvatarData: refreshAvatarData
                            )
                        }
                        LabeledContent("Access") {
                            Text("Shared via link")
                                .foregroundStyle(.secondary)
                        }
                        LabeledContent("Permission") {
                            Text(currentCanvas.effectiveCloudPermission.label)
                                .foregroundStyle(.secondary)
                        }
                        if let onSaveSharedCopy {
                            Button {
                                Task { await onSaveSharedCopy() }
                            } label: {
                                Label("Save a copy", systemImage: "doc.on.doc")
                                    .foregroundStyle(
                                        currentCanvas.canCopyOrExportCloudDocument
                                            ? Color.accentColor
                                            : Color.secondary
                                    )
                            }
                            .disabled(!currentCanvas.canCopyOrExportCloudDocument)
                        }
                    }
                } else if let sharingContext, let sharingDataSource {
                    GeoJSONDocumentSharingSection(
                        context: sharingContext,
                        dataSource: sharingDataSource,
                        cachedAvatarData: cachedAvatarData,
                        refreshAvatarData: refreshAvatarData,
                        currentUserHasActivePro: currentUserHasActivePro,
                        onProFeatureRequired: onSharingProFeatureRequired,
                        onLeft: onLeftSharedPlan,
                        onSaveCopy: onSaveSharedCopy
                    )
                }

                if let publishUnavailableMessage = availability.publishUnavailableMessage {
                    Section("Publish") {
                        Text(publishUnavailableMessage)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    SavedCanvasPublishSectionView(
                        savedCanvas: currentCanvas,
                        publishSectionState: publishSectionState,
                        activePublishAction: activePublishAction,
                        publishStatusMessage: publishStatusMessage,
                        canManagePublish: canManagePublish,
                        isEditingPublishMetadata: $isEditingPublishMetadata,
                        editablePublishedTitle: $editablePublishedTitle,
                        editablePublishedDescription: $editablePublishedDescription,
                        editablePublishedVisibility: $editablePublishedVisibility,
                        publishMetadataFocusedField: $publishMetadataFocusedField,
                        canApplyPublishMetadata: canApplyPublishMetadata,
                        onApplyPublishMetadata: { Task { await applyPublishMetadata() } },
                        onCancelEditingPublishMetadata: {
                            isEditingPublishMetadata = false
                            syncPublishEditorState()
                        },
                        onBeginEditingPublishMetadata: { isEditingPublishMetadata = true },
                        onRebuildPublishedSnapshot: { Task { await rebuildPublishedSnapshot() } },
                        onUnpublishRequested: { Task { await unpublish() } },
                        onPublishRequested: { isPresentingPublishDialog = true }
                    )
                }
            }
            .sheet(isPresented: $isPresentingCopyDialog) {
                CanvasCopyDialogView(
                    sourceName: currentCanvas.name,
                    onDismiss: { isPresentingCopyDialog = false },
                    onConfirm: { name, enableSync in
                        isPresentingCopyDialog = false
                        onCreateCopy?(name, enableSync)
                    }
                )
                .presentationDetents([.height(260), .medium])
                .presentationDragIndicator(.visible)
            }
            .navigationTitle("Canvas info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        canvasInfoFocusedField = nil
                        publishMetadataFocusedField = nil
                    }
                }
                if hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if hasChanges && resolvedInfoConfirmLabel == "Apply" {
                        Button {
                            Task { await applyInfoChanges() }
                        } label: {
                            if isApplyingInfoChanges {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(resolvedInfoConfirmLabel)
                            }
                        }
                        .disabled(isTitleMissing || isApplyingInfoChanges)
                    } else if hasChanges {
                        Button(resolvedInfoConfirmLabel, action: onDismiss)
                            .disabled(isTitleMissing)
                    } else {
                        Button("Done", action: onDismiss)
                    }
                }
            }
            .alert("Couldn't update plan info", isPresented: Binding(
                get: { infoSaveErrorMessage != nil },
                set: { if !$0 { infoSaveErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(infoSaveErrorMessage ?? "")
            }
            .syncDisableConfirmation(
                copy: disableSyncDialogCopy,
                isPresented: $isPresentingDisableSyncConfirmation,
                onConfirm: { runSyncAction(.disable) { await onDisableSyncRequested(currentCanvas) } }
            )
            .task(id: [currentCanvas.id, currentCanvas.cloud.cloudDocumentID ?? "", currentCanvas.publish.publishedDocumentID ?? "", currentCanvas.publish.publishedSlug ?? ""].joined(separator: "|")) {
                syncPublishEditorState()
                guard availability.publishUnavailableMessage == nil,
                      shouldAutoRefreshPublishState(canvas: currentCanvas),
                      activePublishAction == nil else {
                    publishSectionState = canManagePublish ? .ready : .unavailable
                    publishErrorMessage = nil
                    return
                }
                await refreshPublishStatus()
            }
            .sheet(isPresented: $isPresentingPublishDialog) {
                SavedCanvasInitialPublishDialog(
                    initialTitle: currentCanvas.name,
                    initialDescription: currentCanvas.notes,
                    enabled: activePublishAction == nil,
                    onDismiss: { isPresentingPublishDialog = false },
                    onConfirm: { title, description, visibility in
                        Task {
                            await publish(
                                request: GeoJSONPublishUpsertRequest(
                                    title: title,
                                    description: description,
                                    visibility: visibility
                                )
                            )
                        }
                    }
                )
            }
        }
    }

    private func runSyncAction(
        _ action: SavedCanvasSyncAction,
        operation: @escaping () async -> SavedCanvas?
    ) {
        guard activeSyncAction == nil else { return }
        activeSyncAction = action
        Task {
            defer { activeSyncAction = nil }
            _ = await operation()
        }
    }

    private var canApplyPublishMetadata: Bool {
        guard activePublishAction == nil else {
            return false
        }
        let trimmedTitle = editablePublishedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return false
        }
        return trimmedTitle != (currentCanvas.publish.publishedTitle ?? "") ||
            editablePublishedDescription != (currentCanvas.publish.publishedDescription ?? "") ||
            editablePublishedVisibility != currentCanvas.publish.publishedVisibility
    }

    private func applyInfoChanges() async {
        isApplyingInfoChanges = true
        defer { isApplyingInfoChanges = false }

        do {
            try await onApplyChanges()
        } catch {
            infoSaveErrorMessage = resolveSavedCanvasActionErrorMessage(
                error,
                fallback: "Couldn't update plan info right now."
            )
        }
    }

    func syncPublishEditorState() {
        editablePublishedTitle = currentCanvas.publish.publishedTitle ?? ""
        editablePublishedDescription = currentCanvas.publish.publishedDescription ?? ""
        editablePublishedVisibility = currentCanvas.publish.publishedVisibility ?? .public
    }

    func refreshPublishStatus() async {
        publishSectionState = .loading
        publishErrorMessage = nil
        do {
            _ = try await onRefreshPublishState(currentCanvas)
            publishSectionState = .ready
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't load publish status right now.")
        }
    }

    func publish(request: GeoJSONPublishUpsertRequest) async {
        activePublishAction = .publish
        publishErrorMessage = nil
        do {
            _ = try await onPublishRequested(currentCanvas, request)
            publishSectionState = .ready
            isPresentingPublishDialog = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't publish this plan right now.")
        }
        activePublishAction = nil
    }

    func applyPublishMetadata() async {
        activePublishAction = .applyMetadata
        publishErrorMessage = nil
        do {
            let request = try GeoJSONPublishMetadataPatchRequest(
                title: editablePublishedTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                description: editablePublishedDescription,
                visibility: editablePublishedVisibility
            )
            _ = try await onPatchPublishMetadata(currentCanvas, request)
            publishSectionState = .ready
            isEditingPublishMetadata = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't update published metadata right now.")
        }
        activePublishAction = nil
    }

    func rebuildPublishedSnapshot() async {
        activePublishAction = .rebuild
        publishErrorMessage = nil
        do {
            _ = try await onRebuildPublishedSnapshot(currentCanvas)
            publishSectionState = .ready
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't republish new version right now.")
        }
        activePublishAction = nil
    }

    func unpublish() async {
        activePublishAction = .unpublish
        publishErrorMessage = nil
        do {
            _ = try await onUnpublishRequested(currentCanvas)
            publishSectionState = .ready
            isEditingPublishMetadata = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't unpublish this plan right now.")
        }
        activePublishAction = nil
    }

}

struct SavedCanvasSectionActionButton: View {
    let title: String
    let role: ButtonRole?
    let isEnabled: Bool
    let isPending: Bool
    let action: () -> Void

    init(
        _ title: String,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        isPending: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.isEnabled = isEnabled
        self.isPending = isPending
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            if isPending {
                ProgressView()
                    .controlSize(.small)
            } else {
                Text(title)
            }
        }
        .disabled(!isEnabled || isPending)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum SavedCanvasSyncAction: Equatable {
    case enable
    case disable
    case retry
}

private struct SavedCanvasSyncSectionView: View {
    let savedCanvas: SavedCanvas
    let syncState: LibraryCanvasSyncUIState
    let activeAction: SavedCanvasSyncAction?
    let onEnableSyncRequested: () -> Void
    let onDisableSyncRequested: () -> Void
    let onRetrySyncRequested: () -> Void
    let onResolveSyncRequested: () -> Void

    var body: some View {
        Section {
            Text(buildLibraryCanvasSyncDetailMessage(canvas: savedCanvas))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let metaLine = buildLibraryCanvasSyncMetaLine(canvas: savedCanvas) {
                Text(metaLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !savedCanvas.syncEnabled {
                SavedCanvasSectionActionButton(
                    "Enable sync",
                    isEnabled: activeAction == nil,
                    isPending: activeAction == .enable,
                    action: onEnableSyncRequested
                )
            } else if !savedCanvas.isSharedPlan {
                SavedCanvasSectionActionButton(
                    "Disable sync",
                    role: .destructive,
                    isEnabled: activeAction == nil,
                    isPending: activeAction == .disable,
                    action: onDisableSyncRequested
                )
            }
            if syncState.retryAvailable {
                SavedCanvasSectionActionButton(
                    syncState.badge == .dirty ? "Sync now" : "Retry sync",
                    isEnabled: activeAction == nil,
                    isPending: activeAction == .retry,
                    action: onRetrySyncRequested
                )
            }
            if syncState.conflictPrompt != nil {
                SavedCanvasSectionActionButton(
                    syncState.badge == .outOfDate ? "Sync" : "Review sync options",
                    isEnabled: activeAction == nil,
                    action: onResolveSyncRequested
                )
            }
        } header: {
            HStack {
                Text("Cloud sync")
                Spacer()
                LibrarySyncStatusChipView(chip: syncState.chip)
            }
        }
    }
}

enum SavedCanvasPublishedMetadataField: Hashable {
    case title
    case description
}

struct SavedCanvasPublishedMetadataEditorView: View {
    @Binding var title: String
    @Binding var description: String
    @Binding var visibility: GeoJSONPublishedVisibility
    @FocusState.Binding var focusedField: SavedCanvasPublishedMetadataField?

    var body: some View {
        Text("Published copy")
            .font(.subheadline.weight(.semibold))
        TextField("Published title", text: $title)
            .focused($focusedField, equals: .title)
        TextField("Published description", text: $description, axis: .vertical)
            .focused($focusedField, equals: .description)
            .lineLimit(3, reservesSpace: true)
        SavedCanvasPublishVisibilitySelector(selection: $visibility)
            .onAppear {
                focusedField = .title
            }
    }
}

struct SavedCanvasPublishedMetadataSummaryView: View {
    let savedCanvas: SavedCanvas

    var body: some View {
        savedCanvasPublishSummaryRow(label: "Title", value: savedCanvas.publish.publishedTitle, emptyValue: "No title")
        savedCanvasPublishSummaryRow(label: "Description", value: savedCanvas.publish.publishedDescription, emptyValue: "No description")
        savedCanvasPublishSummaryRow(
            label: "Visibility",
            value: savedCanvas.publish.publishedVisibility.map(libraryPublishVisibilityTitle),
            emptyValue: "Unknown"
        )
    }
}

struct SavedCanvasPublishedMetadataStatusView: View {
    let savedCanvas: SavedCanvas

    var body: some View {
        if let moderation = savedCanvas.publish.publishedModerationStatus?.trimmingCharacters(in: .whitespacesAndNewlines), !moderation.isEmpty {
            savedCanvasPublishSummaryRow(label: "Moderation", value: moderation.capitalized, emptyValue: "Unknown")
        }
        if let snapshot = buildPublishedVersionSummary(
            sourceVersion: savedCanvas.publish.publishedSourceVersion,
            localCloudVersion: savedCanvas.cloud.cloudVersion
        ) {
            savedCanvasPublishSummaryRow(label: "Snapshot", value: snapshot, emptyValue: "")
        }
        if let sizeLabel = libraryDocumentSizeString(savedCanvas.publish.publishedSizeBytes) {
            savedCanvasPublishSummaryRow(label: "Size", value: sizeLabel, emptyValue: "")
        }
        if let updatedAt = formatLibraryPublishedDateTime(savedCanvas.publish.publishedUpdatedAt) {
            savedCanvasPublishSummaryRow(label: "Updated", value: updatedAt, emptyValue: "")
        }
    }
}

struct SavedCanvasPublishedManagementActionsView: View {
    let savedCanvas: SavedCanvas
    let activePublishAction: SavedCanvasPublishAction?
    let isEditingPublishMetadata: Bool
    let canApplyPublishMetadata: Bool
    let onApplyPublishMetadata: () -> Void
    let onCancelEditingPublishMetadata: () -> Void
    let onBeginEditingPublishMetadata: () -> Void
    let onRebuildPublishedSnapshot: () -> Void
    let onUnpublishRequested: () -> Void

    var body: some View {
        if isEditingPublishMetadata {
            SavedCanvasSectionActionButton(
                "Apply metadata",
                isEnabled: canApplyPublishMetadata,
                isPending: activePublishAction == .applyMetadata,
                action: onApplyPublishMetadata
            )
            SavedCanvasSectionActionButton(
                "Cancel editing",
                role: .cancel,
                isEnabled: activePublishAction == nil,
                action: onCancelEditingPublishMetadata
            )
        } else {
            SavedCanvasSectionActionButton(
                "Edit published metadata",
                isEnabled: activePublishAction == nil,
                action: onBeginEditingPublishMetadata
            )
        }
        SavedCanvasSectionActionButton(
            "Republish new version",
            isEnabled: canRebuildPublishedSnapshot(canvas: savedCanvas) && activePublishAction == nil,
            isPending: activePublishAction == .rebuild,
            action: onRebuildPublishedSnapshot
        )
        SavedCanvasSectionActionButton(
            "Unpublish",
            role: .destructive,
            isEnabled: activePublishAction == nil,
            isPending: activePublishAction == .unpublish,
            action: onUnpublishRequested
        )
    }
}

struct SavedCanvasPublishSectionView: View {
    let savedCanvas: SavedCanvas
    let publishSectionState: SavedCanvasPublishSectionState
    let activePublishAction: SavedCanvasPublishAction?
    let publishStatusMessage: String?
    let canManagePublish: Bool
    @Binding var isEditingPublishMetadata: Bool
    @Binding var editablePublishedTitle: String
    @Binding var editablePublishedDescription: String
    @Binding var editablePublishedVisibility: GeoJSONPublishedVisibility
    @FocusState.Binding var publishMetadataFocusedField: SavedCanvasPublishedMetadataField?
    let canApplyPublishMetadata: Bool
    let onApplyPublishMetadata: () -> Void
    let onCancelEditingPublishMetadata: () -> Void
    let onBeginEditingPublishMetadata: () -> Void
    let onRebuildPublishedSnapshot: () -> Void
    let onUnpublishRequested: () -> Void
    let onPublishRequested: () -> Void

    var body: some View {
        Section("Publish") {
            if let publishStatusMessage {
                Text(publishStatusMessage)
                    .font(.footnote)
                    .foregroundStyle(publishSectionState == .error ? .red : .secondary)
            }
            if activePublishAction == .load {
                ProgressView()
            }
            if canManagePublish {
                if savedCanvas.publish.isPublished {
                    if isEditingPublishMetadata {
                        SavedCanvasPublishedMetadataEditorView(
                            title: $editablePublishedTitle,
                            description: $editablePublishedDescription,
                            visibility: $editablePublishedVisibility,
                            focusedField: $publishMetadataFocusedField
                        )
                    } else {
                        SavedCanvasPublishedMetadataSummaryView(savedCanvas: savedCanvas)
                    }
                    SavedCanvasPublishedMetadataStatusView(savedCanvas: savedCanvas)
                    SavedCanvasPublishedManagementActionsView(
                        savedCanvas: savedCanvas,
                        activePublishAction: activePublishAction,
                        isEditingPublishMetadata: isEditingPublishMetadata,
                        canApplyPublishMetadata: canApplyPublishMetadata,
                        onApplyPublishMetadata: onApplyPublishMetadata,
                        onCancelEditingPublishMetadata: onCancelEditingPublishMetadata,
                        onBeginEditingPublishMetadata: onBeginEditingPublishMetadata,
                        onRebuildPublishedSnapshot: onRebuildPublishedSnapshot,
                        onUnpublishRequested: onUnpublishRequested
                    )
                } else {
                    SavedCanvasSectionActionButton(
                        "Publish",
                        isEnabled: activePublishAction == nil,
                        isPending: activePublishAction == .publish,
                        action: onPublishRequested
                    )
                }
            }
            if let activePublishAction, activePublishAction != .load {
                Text(libraryPublishActionProgressMessage(activePublishAction))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct SavedCanvasPublishVisibilitySelector: View {
    @Binding var selection: GeoJSONPublishedVisibility

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Visibility")
                .font(.subheadline.weight(.semibold))
            ForEach(libraryPublishVisibilityOptions()) { option in
                Button {
                    selection = option.visibility
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: selection == option.visibility ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(.tint)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.title)
                                .foregroundStyle(.primary)
                            Text(option.description)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

@ViewBuilder
func savedCanvasPublishSummaryRow(label: String, value: String?, emptyValue: String) -> some View {
    LabeledContent(label) {
        SelectableTextView(
            text: value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value! : emptyValue,
            textAlignment: .right
        )
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct SavedCanvasInitialPublishDialog: View {
    enum Field {
        case title
        case description
    }

    let initialTitle: String
    let initialDescription: String
    let enabled: Bool
    let onDismiss: () -> Void
    let onConfirm: (_ title: String, _ description: String, _ visibility: GeoJSONPublishedVisibility) -> Void

    @State private var title: String
    @State private var description: String
    @State private var visibility: GeoJSONPublishedVisibility = .public
    @FocusState private var focusedField: Field?

    init(
        initialTitle: String,
        initialDescription: String,
        enabled: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping (_ title: String, _ description: String, _ visibility: GeoJSONPublishedVisibility) -> Void
    ) {
        self.initialTitle = initialTitle
        self.initialDescription = initialDescription
        self.enabled = enabled
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
        _title = State(initialValue: initialTitle)
        _description = State(initialValue: initialDescription)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                    .focused($focusedField, equals: .title)
                TextField("Description", text: $description, axis: .vertical)
                    .focused($focusedField, equals: .description)
                    .lineLimit(3, reservesSpace: true)
                SavedCanvasPublishVisibilitySelector(selection: $visibility)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Publish plan")
            .onAppear {
                focusedField = .title
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Publish") {
                        onConfirm(title.trimmingCharacters(in: .whitespacesAndNewlines), description, visibility)
                    }
                    .disabled(!enabled || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

