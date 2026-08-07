import SwiftUI

/// Reusable information and cloud-management sheet for a persisted plan.
enum SavedCanvasPublishSectionState {
    case unavailable
    case loading
    case ready
    case error
}

struct SavedCanvasInfoSheetView: View {
    let savedCanvas: SavedCanvas
    @Binding var title: String
    @Binding var notes: String
    let requiresNonBlankTitle: Bool
    let stats: [CanvasInfoStatItem]
    let onCancel: () -> Void
    let onDismiss: () -> Void
    let onApplyChanges: () async throws -> Void
    let onEnableSyncRequested: () -> Void
    let onDisableSyncRequested: () -> Void
    let onRetrySyncRequested: () -> Void
    let onResolveSyncRequested: () -> Void
    let onRefreshPublishState: () async throws -> SavedCanvas
    let onPublishRequested: (GeoJSONPublishUpsertRequest) async throws -> SavedCanvas
    let onPatchPublishMetadata: (GeoJSONPublishMetadataPatchRequest) async throws -> SavedCanvas
    let onRebuildPublishedSnapshot: () async throws -> SavedCanvas
    let onUnpublishRequested: () async throws -> SavedCanvas

    @State private var publishSectionState: SavedCanvasPublishSectionState = .ready
    @State private var activePublishAction: SavedCanvasPublishAction?
    @State private var publishErrorMessage: String?
    @State private var isPresentingDisableSyncConfirmation = false
    @State private var isPresentingPublishDialog = false
    @State private var isEditingPublishMetadata = false
    @State private var editablePublishedTitle = ""
    @State private var editablePublishedDescription = ""
    @State private var editablePublishedVisibility: GeoJSONPublishedVisibility = .public
    @State private var isApplyingInfoChanges = false
    @State private var infoSaveErrorMessage: String?
    @FocusState private var canvasInfoFocusedField: CanvasInfoDetailsField?
    @FocusState private var publishMetadataFocusedField: SavedCanvasPublishedMetadataField?

    private var isTitleMissing: Bool {
        requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasChanges: Bool {
        savedCanvas.name.trimmingCharacters(in: .whitespacesAndNewlines) != title.trimmingCharacters(in: .whitespacesAndNewlines) ||
            savedCanvas.notes.trimmingCharacters(in: .whitespacesAndNewlines) != notes.trimmingCharacters(in: .whitespacesAndNewlines)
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
        buildLibraryCanvasSyncUIState(canvas: savedCanvas)
    }

    private var canManagePublish: Bool {
        savedCanvas.syncEnabled
    }

    private var disableSyncDialogCopy: SavedCanvasActionDialogCopy {
        buildSavedCanvasDisableSyncDialogCopy(canvas: savedCanvas)
    }

    var body: some View {
        NavigationStack {
            Form {
                CanvasInfoDetailsSectionView(
                    title: $title,
                    notes: $notes,
                    requiresNonBlankTitle: requiresNonBlankTitle,
                    focusedField: $canvasInfoFocusedField
                )

                CanvasInfoStatsSectionView(stats: stats)

                SavedCanvasSyncSectionView(
                    savedCanvas: savedCanvas,
                    syncState: syncState,
                    onEnableSyncRequested: onEnableSyncRequested,
                    onDisableSyncRequested: { isPresentingDisableSyncConfirmation = true },
                    onRetrySyncRequested: onRetrySyncRequested,
                    onResolveSyncRequested: onResolveSyncRequested
                )

                SavedCanvasPublishSectionView(
                    savedCanvas: savedCanvas,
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
                    if hasChanges {
                        Button("Apply") {
                            Task { await applyInfoChanges() }
                        }
                        .disabled(isTitleMissing || isApplyingInfoChanges)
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
            .alert(
                disableSyncDialogCopy.title,
                isPresented: $isPresentingDisableSyncConfirmation
            ) {
                Button(
                    disableSyncDialogCopy.confirmLabel,
                    role: .destructive,
                    action: onDisableSyncRequested
                )
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(disableSyncDialogCopy.message)
            }
            .task(id: [savedCanvas.id, savedCanvas.cloud.cloudDocumentID ?? "", savedCanvas.publish.publishedDocumentID ?? "", savedCanvas.publish.publishedSlug ?? ""].joined(separator: "|")) {
                syncPublishEditorState()
                guard shouldAutoRefreshPublishState(canvas: savedCanvas), activePublishAction == nil else {
                    publishSectionState = canManagePublish ? .ready : .unavailable
                    publishErrorMessage = nil
                    return
                }
                await refreshPublishStatus()
            }
            .sheet(isPresented: $isPresentingPublishDialog) {
                SavedCanvasInitialPublishDialog(
                    initialTitle: savedCanvas.name,
                    initialDescription: savedCanvas.notes,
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

    private var canApplyPublishMetadata: Bool {
        guard activePublishAction == nil else {
            return false
        }
        let trimmedTitle = editablePublishedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return false
        }
        return trimmedTitle != (savedCanvas.publish.publishedTitle ?? "") ||
            editablePublishedDescription != (savedCanvas.publish.publishedDescription ?? "") ||
            editablePublishedVisibility != savedCanvas.publish.publishedVisibility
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
        editablePublishedTitle = savedCanvas.publish.publishedTitle ?? ""
        editablePublishedDescription = savedCanvas.publish.publishedDescription ?? ""
        editablePublishedVisibility = savedCanvas.publish.publishedVisibility ?? .public
    }

    func refreshPublishStatus() async {
        publishSectionState = .loading
        publishErrorMessage = nil
        do {
            _ = try await onRefreshPublishState()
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
            _ = try await onPublishRequested(request)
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
            _ = try await onPatchPublishMetadata(request)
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
            _ = try await onRebuildPublishedSnapshot()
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
            _ = try await onUnpublishRequested()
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
    let action: () -> Void

    init(
        _ title: String,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some View {
        Button(title, role: role, action: action)
            .disabled(!isEnabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SavedCanvasSyncSectionView: View {
    let savedCanvas: SavedCanvas
    let syncState: LibraryCanvasSyncUIState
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
                SavedCanvasSectionActionButton("Enable sync", action: onEnableSyncRequested)
            } else {
                SavedCanvasSectionActionButton("Disable sync", role: .destructive, action: onDisableSyncRequested)
            }
            if syncState.retryAvailable {
                SavedCanvasSectionActionButton(syncState.badge == .dirty ? "Sync now" : "Retry sync", action: onRetrySyncRequested)
            }
            if syncState.conflictPrompt != nil {
                SavedCanvasSectionActionButton("Review sync options", action: onResolveSyncRequested)
            }
        } header: {
            HStack {
                Text("Cloud sync")
                Spacer()
                LibraryCanvasSyncBadgeView(sync: syncState)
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
            SavedCanvasSectionActionButton("Apply metadata", isEnabled: canApplyPublishMetadata, action: onApplyPublishMetadata)
            SavedCanvasSectionActionButton("Cancel editing", role: .cancel, action: onCancelEditingPublishMetadata)
        } else {
            SavedCanvasSectionActionButton("Edit published metadata", action: onBeginEditingPublishMetadata)
        }
        SavedCanvasSectionActionButton(
            "Republish new version",
            isEnabled: canRebuildPublishedSnapshot(canvas: savedCanvas) && activePublishAction == nil,
            action: onRebuildPublishedSnapshot
        )
        SavedCanvasSectionActionButton(
            "Unpublish",
            role: .destructive,
            isEnabled: activePublishAction == nil,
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
                    SavedCanvasSectionActionButton("Publish", isEnabled: activePublishAction == nil, action: onPublishRequested)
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

