import SwiftUI
import UIKit

@MainActor
struct GeoJSONOwnerIdentityRow: View {
    let owner: GeoJSONDocumentMemberUser
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?

    var body: some View {
        HStack(spacing: 10) {
            GeoJSONSharingIdentityView(
                user: owner,
                secondaryText: owner.username.map { "@\($0)" },
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
            Spacer(minLength: 8)
            Text("Owner")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct GeoJSONSharingIdentityView: View {
    let user: GeoJSONDocumentMemberUser
    let secondaryText: String?
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?

    @ViewBuilder
    var body: some View {
        if user.hasProfile {
            PublishedAuthorIdentityView(
                author: user.publishedAuthor,
                secondaryText: secondaryText,
                avatarSize: 40,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
        } else {
            ProfilelessIdentityView(
                label: user.email ?? "Yama user",
                secondaryText: secondaryText
            )
        }
    }
}

struct GeoJSONDocumentSharingContext: Equatable, Sendable {
    let documentID: String
    let ownerUserID: String
    let permission: GeoJSONDocumentPermission
    let currentUserID: String
    var restrictions: Set<String> = []

    var isOwner: Bool { ownerUserID == currentUserID }
    var isShared: Bool { !isOwner }
    var canManage: Bool { isOwner || permission.canManageSharing }
    var canCopyOrExport: Bool { !restrictions.contains(geoJSONDocumentRestrictionCopy) }
}

@MainActor
struct GeoJSONDocumentSharingSection: View {
    let context: GeoJSONDocumentSharingContext
    let dataSource: any GeoJSONSharingDataSource
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let currentUserHasActivePro: Bool
    let onProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onLeft: () async -> Void
    let onSaveCopy: (() async -> Void)?

    @State private var response: GeoJSONDocumentMembersResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var activeUserID: String?
    @State private var editingMember: GeoJSONDocumentMember?
    @State private var isAddingPeople = false
    @State private var shareLinks: [GeoJSONDocumentShareLink] = []
    @State private var isLoadingShareLinks = false
    @State private var shareLinkErrorMessage: String?
    @State private var pendingShareLinkRevocation: GeoJSONDocumentShareLink?
    @State private var isRevokingShareLink = false
    @State private var editingShareLink: GeoJSONDocumentShareLink?
    @State private var isCreatingShareLink = false
    @State private var shareSheetItem: GeoJSONShareSheetItem?

    var body: some View {
        Section("Sharing") {
            Text("Direct")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if isLoading && response == nil {
                ProgressView("Loading people…")
            } else if let errorMessage, response == nil {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button("Retry") {
                    Task { await loadMembers() }
                }
            } else if let response {
                if !context.isOwner {
                    GeoJSONOwnerIdentityRow(
                        owner: response.owner,
                        cachedAvatarData: cachedAvatarData,
                        refreshAvatarData: refreshAvatarData
                    )
                }

                ForEach(groupedMembers) { group in
                    ForEach(group.members) { member in
                        memberRow(member)
                    }
                }

                if context.canManage {
                    Button {
                        if directAddRequiresPro {
                            onProFeatureRequired(.directSharing)
                        } else {
                            isAddingPeople = true
                        }
                    } label: {
                        Label("Add", systemImage: "person.badge.plus")
                    }
                    .disabled(activeUserID != nil)
                }

                if context.isShared {
                    if let onSaveCopy {
                        Button {
                            Task { await onSaveCopy() }
                        } label: {
                            Label("Save a copy", systemImage: "doc.on.doc")
                                .foregroundStyle(
                                    context.canCopyOrExport ? Color.accentColor : Color.secondary
                                )
                        }
                        .disabled(!context.canCopyOrExport)
                    }
                    Button("Leave plan", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await leavePlan() }
                    }
                    .disabled(activeUserID != nil)
                }
            }

            if context.canManage {
                Text("Link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if isLoadingShareLinks && shareLinks.isEmpty {
                    ProgressView("Loading links…")
                } else if let shareLinkErrorMessage, shareLinks.isEmpty {
                    Text(shareLinkErrorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    Button("Retry") {
                        Task { await loadShareLinks() }
                    }
                } else {
                    ForEach(shareLinks) { link in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(link.name)
                                    .lineLimit(1)
                                Text("\(link.permission.label) · \(shareLinkExpiryLabel(link.expiresAt))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu {
                                if let url = try? GeoJSONShareLinkRouting.buildURL(
                                    documentID: context.documentID,
                                    token: link.token
                                ) {
                                    Button {
                                        if shareLinkMutationRequiresPro {
                                            onProFeatureRequired(.shareLinks)
                                        } else {
                                            copyShareLink(url)
                                        }
                                    } label: {
                                        Label("Copy link", systemImage: "doc.on.doc")
                                    }

                                    Button {
                                        if shareLinkMutationRequiresPro {
                                            onProFeatureRequired(.shareLinks)
                                        } else {
                                            shareSheetItem = GeoJSONShareSheetItem(url: url)
                                        }
                                    } label: {
                                        Label("Share link", systemImage: "square.and.arrow.up")
                                    }

                                    Divider()
                                }

                                Button {
                                    if shareLinkMutationRequiresPro {
                                        onProFeatureRequired(.shareLinks)
                                    } else {
                                        editingShareLink = link
                                    }
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }

                                Divider()

                                Button(role: .destructive) {
                                    pendingShareLinkRevocation = link
                                } label: {
                                    Label("Revoke", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .frame(width: 32, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Share link actions")
                            .disabled(isRevokingShareLink)
                        }
                    }

                    Button {
                        if shareLinkMutationRequiresPro {
                            onProFeatureRequired(.shareLinks)
                        } else {
                            isCreatingShareLink = true
                        }
                    } label: {
                        Label("Create link", systemImage: "link.badge.plus")
                    }
                    .disabled(isRevokingShareLink)
                }
            }
        }
        .task(id: context.documentID) {
            await loadMembers()
            if context.canManage {
                await loadShareLinks()
            }
        }
        .confirmationDialog(
            "Revoke share link?",
            isPresented: Binding(
                get: { pendingShareLinkRevocation != nil },
                set: { if !$0 { pendingShareLinkRevocation = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingShareLinkRevocation
        ) { link in
            Button("Revoke", role: .destructive) {
                Task { await revokeShareLink(link) }
            }
            Button("Cancel", role: .cancel) {
                pendingShareLinkRevocation = nil
            }
        } message: { _ in
            Text("Anyone relying on this link will lose access after their app next validates it.")
        }
        .sheet(item: $shareSheetItem) { item in
            GeoJSONShareSheet(url: item.url)
        }
        .navigationDestination(isPresented: $isAddingPeople) {
            GeoJSONAddPeopleView(
                documentID: context.documentID,
                dataSource: dataSource,
                excludedUserIDs: excludedUserIDs,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData,
                isOwner: context.isOwner,
                onProFeatureRequired: onProFeatureRequired,
                onAdded: {
                    await loadMembers()
                }
            )
        }
        .navigationDestination(isPresented: $isCreatingShareLink) {
            GeoJSONCreateShareLinkView(
                documentID: context.documentID,
                dataSource: dataSource,
                isOwner: context.isOwner,
                onProFeatureRequired: onProFeatureRequired,
                onCreated: {
                    await loadShareLinks()
                }
            )
        }
        .navigationDestination(
            isPresented: Binding(
                get: { editingMember != nil },
                set: { if !$0 { editingMember = nil } }
            )
        ) {
            if let member = editingMember {
                GeoJSONMemberAccessView(
                    title: displayName(member.user),
                    initialPermission: member.permission,
                    initialRestrictions: member.restrictions,
                    includeRemove: true,
                    onSave: { permission, restrictions in
                        await updateMember(
                            member.user.userID,
                            permission: permission,
                            restrictions: restrictions
                        )
                    },
                    onRemove: {
                        await removeMember(member.user.userID)
                    }
                )
            }
        }
        .navigationDestination(
            isPresented: Binding(
                get: { editingShareLink != nil },
                set: { if !$0 { editingShareLink = nil } }
            )
        ) {
            if let link = editingShareLink {
                GeoJSONEditShareLinkView(
                    documentID: context.documentID,
                    link: link,
                    dataSource: dataSource,
                    isOwner: context.isOwner,
                    onProFeatureRequired: onProFeatureRequired,
                    onUpdated: { updated in
                        if let index = shareLinks.firstIndex(where: { $0.id == updated.id }) {
                            shareLinks[index] = updated
                        }
                    }
                )
            }
        }
    }

    private var directAddRequiresPro: Bool {
        guard let response else {
            return false
        }
        return GeoJSONSharingEntitlementPolicy.requiresProToAddMember(
            isOwner: context.isOwner,
            currentUserHasActivePro: currentUserHasActivePro,
            directMemberCount: response.members.count
        )
    }

    private var shareLinkMutationRequiresPro: Bool {
        GeoJSONSharingEntitlementPolicy.requiresProForShareLinkMutation(
            isOwner: context.isOwner,
            currentUserHasActivePro: currentUserHasActivePro
        )
    }

    private var excludedUserIDs: Set<String> {
        Set(
            [response?.owner.userID, context.currentUserID].compactMap { $0 }
                + (response?.members.map(\.user.userID) ?? [])
        )
    }

    private struct MemberGroup: Identifiable {
        let permission: GeoJSONDocumentPermission
        let members: [GeoJSONDocumentMember]

        var id: GeoJSONDocumentPermission { permission }
    }

    private var groupedMembers: [MemberGroup] {
        let members = response?.members ?? []
        return [GeoJSONDocumentPermission.manager, .editor, .viewer].map { permission in
            MemberGroup(
                permission: permission,
                members: members
                    .filter { $0.permission == permission }
                    .sorted { displayName($0.user).localizedCaseInsensitiveCompare(displayName($1.user)) == .orderedAscending }
            )
        }
    }

    @ViewBuilder
    private func memberRow(_ member: GeoJSONDocumentMember) -> some View {
        HStack(spacing: 10) {
            GeoJSONSharingIdentityView(
                user: member.user,
                secondaryText: member.user.userID == context.currentUserID
                    ? "You · \(member.permission.label)"
                    : member.user.username.map { "@\($0)" },
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
            Spacer(minLength: 8)

            if context.canManage && member.user.userID != context.currentUserID {
                Button {
                    editingMember = member
                } label: {
                    if activeUserID == member.user.userID {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(member.permission.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(activeUserID != nil)
            } else {
                Text(member.permission.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func displayName(_ user: GeoJSONDocumentMemberUser) -> String {
        user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? user.username
            ?? user.email
            ?? user.userID
    }

    private func loadShareLinks() async {
        guard context.canManage else {
            shareLinks = []
            return
        }
        isLoadingShareLinks = true
        defer { isLoadingShareLinks = false }
        do {
            shareLinks = try await dataSource.listDocumentShareLinks(documentID: context.documentID)
            shareLinkErrorMessage = nil
        } catch {
            shareLinkErrorMessage = "Couldn't load share links."
        }
    }

    private func revokeShareLink(_ link: GeoJSONDocumentShareLink) async {
        guard !isRevokingShareLink else { return }
        isRevokingShareLink = true
        defer {
            isRevokingShareLink = false
            pendingShareLinkRevocation = nil
        }
        do {
            try await dataSource.revokeDocumentShareLink(
                documentID: context.documentID,
                linkID: link.id
            )
            shareLinks.removeAll { $0.id == link.id }
            shareLinkErrorMessage = nil
        } catch {
            shareLinkErrorMessage = "Couldn't revoke share link."
        }
    }

    private func loadMembers() async {
        isLoading = true
        defer { isLoading = false }
        do {
            response = try await dataSource.listDocumentMembers(documentID: context.documentID)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't load sharing right now."
        }
    }

    private func updateMember(
        _ userID: String,
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String>
    ) async {
        activeUserID = userID
        defer { activeUserID = nil }
        do {
            try await dataSource.putDocumentMember(
                documentID: context.documentID,
                userID: userID,
                permission: permission,
                restrictions: restrictions
            )
            await loadMembers()
            editingMember = nil
        } catch {
            errorMessage = "Couldn't update access."
        }
    }

    private func removeMember(_ userID: String) async {
        activeUserID = userID
        defer { activeUserID = nil }
        do {
            try await dataSource.deleteDocumentMember(documentID: context.documentID, userID: userID)
            await loadMembers()
            editingMember = nil
        } catch {
            errorMessage = "Couldn't remove this person."
        }
    }

    private func leavePlan() async {
        activeUserID = context.currentUserID
        defer { activeUserID = nil }
        do {
            try await dataSource.deleteDocumentMember(documentID: context.documentID, userID: context.currentUserID)
            await onLeft()
        } catch {
            errorMessage = "Couldn't leave this plan."
        }
    }
}

private func sharingActionFailureMessage(
    _ error: Error,
    isOwner: Bool,
    feature: GeoJSONSharingProFeature,
    onProFeatureRequired: (GeoJSONSharingProFeature) -> Void,
    fallbackMessage: String
) -> String? {
    let restriction = geoJSONSharingServerRestriction(from: error)
    let matchesFeature: Bool
    switch feature {
    case .directSharing:
        matchesFeature = restriction == .memberLimitReached
    case .shareLinks:
        matchesFeature = restriction == .proRequired
    }

    guard matchesFeature else {
        return fallbackMessage
    }
    if isOwner {
        onProFeatureRequired(feature)
        return nil
    }
    switch feature {
    case .directSharing:
        return "The plan owner needs Pro to share with more than one person."
    case .shareLinks:
        return "The plan owner needs Pro to create or edit share links."
    }
}

private enum GeoJSONShareLinkExpiryOption: String, CaseIterable, Identifiable {
    case noExpiry
    case oneDay
    case sevenDays
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .noExpiry: "No expiry"
        case .oneDay: "1 day"
        case .sevenDays: "7 days"
        case .custom: "Custom"
        }
    }

    var days: Int? {
        switch self {
        case .oneDay: 1
        case .sevenDays: 7
        case .noExpiry, .custom: nil
        }
    }
}

@MainActor
private struct GeoJSONCreateShareLinkView: View {
    @Environment(\.dismiss) private var dismiss

    let documentID: String
    let dataSource: any GeoJSONSharingDataSource
    let isOwner: Bool
    let onProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onCreated: () async -> Void

    @State private var name = ""
    @State private var permission: GeoJSONDocumentPermission = .viewer
    @State private var restrictions: Set<String> = []
    @State private var expiry: GeoJSONShareLinkExpiryOption = .noExpiry
    @State private var customExpiryDate =
        Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var createdURL: URL?
    @State private var shareSheetItem: GeoJSONShareSheetItem?
    @State private var isCreating = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let createdURL {
                List {
                    Section {
                        Text("Copy or share this link now, or access it again later from Sharing.")
                            .foregroundStyle(.secondary)
                        Text(createdURL.absoluteString)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }

                    Section {
                        Button(
                            "Share link",
                            systemImage: "square.and.arrow.up"
                        ) {
                            shareSheetItem = GeoJSONShareSheetItem(url: createdURL)
                        }

                        Button(
                            "Copy link",
                            systemImage: "doc.on.doc"
                        ) {
                            copyShareLink(createdURL)
                        }
                    }
                }
                .navigationTitle("Share link created")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
            } else {
                Form {
                    Section("Name") {
                        TextField(
                            "Link name",
                            text: Binding(
                                get: { name },
                                set: { name = String($0.prefix(50)) }
                            )
                        )
                        .textInputAutocapitalization(.sentences)

                        Text("\(name.count)/50")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section("Permission") {
                        shareLinkSelectionRow(
                            title: GeoJSONDocumentPermission.viewer.label,
                            selected: permission == .viewer
                        ) {
                            permission = .viewer
                        }
                        shareLinkSelectionRow(
                            title: GeoJSONDocumentPermission.editor.label,
                            selected: permission == .editor
                        ) {
                            permission = .editor
                        }
                    }

                    Section("Restrictions") {
                        RestrictionCheckboxRow(
                            title: "Copy / Export",
                            isChecked: restrictionBinding(
                                geoJSONDocumentRestrictionCopy,
                                restrictions: $restrictions
                            )
                        )
                    }

                    Section("Expiry") {
                        ForEach(GeoJSONShareLinkExpiryOption.allCases) { option in
                            shareLinkSelectionRow(
                                title: option.label,
                                selected: expiry == option
                            ) {
                                expiry = option
                            }
                        }

                        if expiry == .custom {
                            DatePicker(
                                "Expiry date",
                                selection: $customExpiryDate,
                                in: minimumCustomExpiryDate...,
                                displayedComponents: .date
                            )
                        }
                    }

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                }
                .navigationTitle("Create share link")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await createLink() }
                        } label: {
                            if isCreating {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text("Create")
                            }
                        }
                        .disabled(isCreating || normalizedName.isEmpty)
                    }
                }
            }
        }
        .sheet(item: $shareSheetItem) { item in
            GeoJSONShareSheet(url: item.url)
        }
    }

    @ViewBuilder
    private func shareLinkSelectionRow(
        title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .disabled(isCreating)
    }

    private var normalizedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var minimumCustomExpiryDate: Date {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: 1, to: startOfToday) ?? Date()
    }

    private func resolvedExpiresAt() -> String? {
        if let days = expiry.days {
            return ISO8601DateFormatter().string(
                from: Date().addingTimeInterval(TimeInterval(days * 24 * 60 * 60))
            )
        }
        guard expiry == .custom else {
            return nil
        }
        let endOfDay = Calendar.current.date(
            bySettingHour: 23,
            minute: 59,
            second: 59,
            of: customExpiryDate
        ) ?? customExpiryDate
        return ISO8601DateFormatter().string(from: endOfDay)
    }

    private func createLink() async {
        guard !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        errorMessage = nil

        do {
            let response = try await dataSource.createDocumentShareLink(
                documentID: documentID,
                name: normalizedName,
                permission: permission,
                expiresAt: resolvedExpiresAt(),
                restrictions: restrictions
            )

            createdURL = try GeoJSONShareLinkRouting.buildURL(
                documentID: documentID,
                token: response.token
            )
            await onCreated()
        } catch {
            errorMessage = sharingActionFailureMessage(
                error,
                isOwner: isOwner,
                feature: .shareLinks,
                onProFeatureRequired: onProFeatureRequired,
                fallbackMessage: "Couldn't create share link."
            )
        }
    }
}

@MainActor
private struct GeoJSONEditShareLinkView: View {
    @Environment(\.dismiss) private var dismiss

    let documentID: String
    let link: GeoJSONDocumentShareLink
    let dataSource: any GeoJSONSharingDataSource
    let isOwner: Bool
    let onProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onUpdated: (GeoJSONDocumentShareLink) -> Void

    @State private var name: String
    @State private var restrictions: Set<String>
    @State private var expiry: GeoJSONShareLinkExpiryOption
    @State private var customExpiryDate: Date
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        documentID: String,
        link: GeoJSONDocumentShareLink,
        dataSource: any GeoJSONSharingDataSource,
        isOwner: Bool,
        onProFeatureRequired: @escaping (GeoJSONSharingProFeature) -> Void,
        onUpdated: @escaping (GeoJSONDocumentShareLink) -> Void
    ) {
        self.documentID = documentID
        self.link = link
        self.dataSource = dataSource
        self.isOwner = isOwner
        self.onProFeatureRequired = onProFeatureRequired
        self.onUpdated = onUpdated

        let existingExpiry = shareLinkExpiryDate(link.expiresAt)
        let startOfToday = Calendar.current.startOfDay(for: Date())
        let minimumCustomExpiryDate =
            Calendar.current.date(byAdding: .day, value: 1, to: startOfToday) ?? Date()
        let fallbackExpiry =
            Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
        _name = State(initialValue: link.name)
        _restrictions = State(initialValue: link.restrictions)
        _expiry = State(initialValue: existingExpiry == nil ? .noExpiry : .custom)
        _customExpiryDate = State(
            initialValue: max(existingExpiry ?? fallbackExpiry, minimumCustomExpiryDate)
        )
    }

    var body: some View {
        Form {
            Section("Name") {
                TextField(
                    "Link name",
                    text: Binding(
                        get: { name },
                        set: { name = String($0.prefix(50)) }
                    )
                )
                .textInputAutocapitalization(.sentences)

                Text("\(name.count)/50")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Permission") {
                Text(link.permission.label)
                    .foregroundStyle(.secondary)
            }

            Section("Restrictions") {
                RestrictionCheckboxRow(
                    title: "Copy / Export",
                    isChecked: restrictionBinding(
                        geoJSONDocumentRestrictionCopy,
                        restrictions: $restrictions
                    ),
                    isEnabled: !isSaving
                )
            }

            Section("Expiry") {
                ForEach(GeoJSONShareLinkExpiryOption.allCases) { option in
                    Button {
                        expiry = option
                    } label: {
                        HStack {
                            Text(option.label)
                                .foregroundStyle(.primary)
                            Spacer()
                            if expiry == option {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .disabled(isSaving)
                }

                if expiry == .custom {
                    DatePicker(
                        "Expiry date",
                        selection: $customExpiryDate,
                        in: minimumCustomExpiryDate...,
                        displayedComponents: .date
                    )
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Edit share link")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .disabled(isSaving || normalizedName.isEmpty)
            }
        }
    }

    private var normalizedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var minimumCustomExpiryDate: Date {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return Calendar.current.date(byAdding: .day, value: 1, to: startOfToday) ?? Date()
    }

    private func resolvedExpiresAt() -> String? {
        if let days = expiry.days {
            return ISO8601DateFormatter().string(
                from: Date().addingTimeInterval(TimeInterval(days * 24 * 60 * 60))
            )
        }
        guard expiry == .custom else {
            return nil
        }
        if let existingExpiry = shareLinkExpiryDate(link.expiresAt),
           Calendar.current.isDate(existingExpiry, inSameDayAs: customExpiryDate) {
            return link.expiresAt
        }
        let endOfDay = Calendar.current.date(
            bySettingHour: 23,
            minute: 59,
            second: 59,
            of: customExpiryDate
        ) ?? customExpiryDate
        return ISO8601DateFormatter().string(from: endOfDay)
    }

    private func save() async {
        guard !isSaving, !normalizedName.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }
        errorMessage = nil

        do {
            let updated = try await dataSource.patchDocumentShareLink(
                documentID: documentID,
                linkID: link.id,
                name: normalizedName,
                expiresAt: resolvedExpiresAt(),
                restrictions: restrictions
            )
            onUpdated(updated)
            dismiss()
        } catch {
            errorMessage = sharingActionFailureMessage(
                error,
                isOwner: isOwner,
                feature: .shareLinks,
                onProFeatureRequired: onProFeatureRequired,
                fallbackMessage: "Couldn't update share link."
            )
        }
    }
}

private struct RestrictionCheckboxRow: View {
    let title: String
    @Binding var isChecked: Bool
    var isEnabled = true

    var body: some View {
        Button {
            isChecked.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)
                Text(title)
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityValue(isChecked ? "Checked" : "Unchecked")
    }
}

private func copyShareLink(_ url: URL) {
    UIPasteboard.general.string = url.absoluteString
    UINotificationFeedbackGenerator().notificationOccurred(.success)
}

private func restrictionBinding(
    _ restriction: String,
    restrictions: Binding<Set<String>>
) -> Binding<Bool> {
    Binding(
        get: { restrictions.wrappedValue.contains(restriction) },
        set: { isEnabled in
            if isEnabled {
                restrictions.wrappedValue.insert(restriction)
            } else {
                restrictions.wrappedValue.remove(restriction)
            }
        }
    )
}

private func shareLinkExpiryDate(_ expiresAt: String?) -> Date? {
    guard let expiresAt else { return nil }
    let standardFormatter = ISO8601DateFormatter()
    let fractionalFormatter = ISO8601DateFormatter()
    fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return standardFormatter.date(from: expiresAt)
        ?? fractionalFormatter.date(from: expiresAt)
}

private func shareLinkExpiryLabel(_ expiresAt: String?) -> String {
    guard let expiresAt else {
        return "No expiry"
    }

    guard let date = shareLinkExpiryDate(expiresAt) else {
        return "Expires " + expiresAt
    }
    return "Expires " + date.formatted(
        .dateTime.day().month(.abbreviated).year()
    )
}

@MainActor
private struct GeoJSONAddPeopleView: View {
    @Environment(\.dismiss) private var dismiss

    let documentID: String
    let dataSource: any GeoJSONSharingDataSource
    let excludedUserIDs: Set<String>
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let isOwner: Bool
    let onProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onAdded: () async -> Void

    @State private var searchQuery = ""
    @State private var searchResults: [GeoJSONUserSearchResult] = []
    @State private var completedSearchQuery = ""
    @State private var isSearching = false
    @State private var activeUserID: String?
    @State private var selectedResult: GeoJSONUserSearchResult?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                TextField("Search people", text: $searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("Search by username, display name or email.")
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            if isSearching {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            } else if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 {
                Section("Results") {
                    ForEach(searchResults) { result in
                        searchResultRow(result)
                    }
                }
            }
        }
        .navigationTitle("Add people")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: searchQuery) {
            await debouncedSearch()
        }
        .navigationDestination(
            isPresented: Binding(
                get: { selectedResult != nil },
                set: { if !$0 { selectedResult = nil } }
            )
        ) {
            if let result = selectedResult {
                GeoJSONMemberAccessView(
                    title: result.displayName ?? result.username.map { "@\($0)" } ?? completedSearchQuery,
                    initialPermission: .viewer,
                    initialRestrictions: [],
                    includeRemove: false,
                    onSave: { permission, restrictions in
                        await addMember(
                            result.userID,
                            permission: permission,
                            restrictions: restrictions
                        )
                    }
                )
            }
        }
    }

    @ViewBuilder
    private func searchResultRow(_ result: GeoJSONUserSearchResult) -> some View {
        HStack(spacing: 10) {
            if result.hasProfile {
                PublishedAuthorIdentityView(
                    author: result.memberUser.publishedAuthor,
                    secondaryText: result.username.map { "@\($0)" },
                    avatarSize: 40,
                    cachedAvatarData: cachedAvatarData,
                    refreshAvatarData: refreshAvatarData
                )
            } else {
                ProfilelessIdentityView(label: completedSearchQuery)
            }
            Spacer(minLength: 8)
            Button("Add") {
                selectedResult = result
            }
            .disabled(activeUserID != nil)
        }
    }

    private func debouncedSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3 else {
            searchResults = []
            completedSearchQuery = ""
            isSearching = false
            errorMessage = nil
            return
        }

        do {
            try await Task.sleep(for: .milliseconds(600))
            try Task.checkCancellation()
            isSearching = true
            defer { isSearching = false }
            searchResults = try await dataSource.searchUsers(query: query)
                .filter { !excludedUserIDs.contains($0.userID) }
            completedSearchQuery = query.lowercased()
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            searchResults = []
            completedSearchQuery = ""
            errorMessage = "Couldn't search users."
        }
    }

    private func addMember(
        _ userID: String,
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String>
    ) async {
        activeUserID = userID
        defer { activeUserID = nil }
        do {
            try await dataSource.putDocumentMember(
                documentID: documentID,
                userID: userID,
                permission: permission,
                restrictions: restrictions
            )
            await onAdded()
            dismiss()
        } catch {
            errorMessage = sharingActionFailureMessage(
                error,
                isOwner: isOwner,
                feature: .directSharing,
                onProFeatureRequired: onProFeatureRequired,
                fallbackMessage: "Couldn't add this person."
            )
        }
    }
}

@MainActor
private struct GeoJSONMemberAccessView: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let includeRemove: Bool
    let onSave: (GeoJSONDocumentPermission, Set<String>) async -> Void
    let onRemove: (() async -> Void)?

    @State private var permission: GeoJSONDocumentPermission
    @State private var restrictions: Set<String>
    @State private var isWorking = false

    init(
        title: String,
        initialPermission: GeoJSONDocumentPermission,
        initialRestrictions: Set<String>,
        includeRemove: Bool,
        onSave: @escaping (GeoJSONDocumentPermission, Set<String>) async -> Void,
        onRemove: (() async -> Void)? = nil
    ) {
        self.title = title
        self.includeRemove = includeRemove
        self.onSave = onSave
        self.onRemove = onRemove
        _permission = State(initialValue: initialPermission)
        _restrictions = State(initialValue: initialRestrictions)
    }

    var body: some View {
        Form {
            Section("Permission") {
                ForEach(GeoJSONDocumentPermission.allCases, id: \.rawValue) { option in
                    Button {
                        permission = option
                    } label: {
                        HStack {
                            Text(option.label)
                                .foregroundStyle(.primary)
                            Spacer()
                            if permission == option {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .disabled(isWorking)
                }
            }

            Section("Restrictions") {
                RestrictionCheckboxRow(
                    title: "Copy / Export",
                    isChecked: restrictionBinding(
                        geoJSONDocumentRestrictionCopy,
                        restrictions: $restrictions
                    ),
                    isEnabled: !isWorking
                )
            }

            if includeRemove, let onRemove {
                Section {
                    Button("Remove", role: .destructive) {
                        Task {
                            isWorking = true
                            await onRemove()
                            isWorking = false
                            dismiss()
                        }
                    }
                    .disabled(isWorking)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        isWorking = true
                        await onSave(permission, restrictions)
                        isWorking = false
                        dismiss()
                    }
                } label: {
                    if isWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Save")
                    }
                }
                .disabled(isWorking)
            }
        }
    }
}

@MainActor
private struct ProfilelessIdentityView: View {
    let label: String
    var secondaryText: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.12))
                Image(systemName: "person.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let secondaryText {
                    Text(secondaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct GeoJSONShareSheetItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct GeoJSONShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: [url],
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ uiViewController: UIActivityViewController,
        context: Context
    ) {}
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
