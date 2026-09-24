import SwiftUI

enum PlanOwnershipFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case mine
    case shared

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .mine: "Mine"
        case .shared: "Shared"
        }
    }

    func includes(isShared: Bool) -> Bool {
        switch self {
        case .all: true
        case .mine: !isShared
        case .shared: isShared
        }
    }
}

func planRowIsShared(_ row: LibraryPlanRow, currentUserID: String) -> Bool {
    switch row {
    case let .local(local):
        local.canvas.isSharedPlan
    case let .cloud(cloud):
        cloud.summary.isShared(with: currentUserID)
    }
}

func filterPlanLibraryGroups(
    _ groups: [LibraryRegionGroup<LibraryPlanRow>],
    filter: PlanOwnershipFilter,
    currentUserID: String
) -> [LibraryRegionGroup<LibraryPlanRow>] {
    groups.compactMap { group in
        let items = group.items.filter {
            filter.includes(isShared: planRowIsShared($0, currentUserID: currentUserID))
        }
        guard !items.isEmpty else { return nil }
        return LibraryRegionGroup(
            regionID: group.regionID,
            regionDisplayLabel: group.regionDisplayLabel,
            items: items
        )
    }
}

struct PlanOwnershipFilterView: View {
    @Binding var selection: PlanOwnershipFilter

    var body: some View {
        Picker("Plan ownership", selection: $selection) {
            ForEach(PlanOwnershipFilter.allCases) { filter in
                Text(filter.label).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Plan ownership")
    }
}

struct SharedPlanIndicatorView: View {
    let permission: GeoJSONDocumentPermission

    var body: some View {
        Label(permission.label, systemImage: "person.2.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

struct GeoJSONDocumentSharingContext: Equatable, Sendable {
    let documentID: String
    let ownerUserID: String
    let permission: GeoJSONDocumentPermission
    let currentUserID: String

    var isOwner: Bool { ownerUserID == currentUserID }
    var isShared: Bool { !isOwner }
    var canManage: Bool { isOwner || permission.canManageSharing }
}

@MainActor
struct GeoJSONDocumentSharingSection: View {
    let context: GeoJSONDocumentSharingContext
    let dataSource: GeoJSONCloudAPI
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let onChanged: () async -> Void
    let onLeft: () async -> Void
    let onSaveCopy: (() async -> Void)?

    @State private var response: GeoJSONDocumentMembersResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var activeUserID: String?

    var body: some View {
        Section("Sharing") {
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
                    identityRow(
                        user: response.owner,
                        trailing: "Owner"
                    )
                }

                ForEach(groupedMembers) { group in
                    if !group.members.isEmpty {
                        Text(group.permission.label + (group.members.count == 1 ? "" : "s"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        ForEach(group.members) { member in
                            memberRow(member)
                        }
                    }
                }

                if context.canManage {
                    NavigationLink {
                        GeoJSONAddPeopleView(
                            documentID: context.documentID,
                            dataSource: dataSource,
                            excludedUserIDs: excludedUserIDs,
                            cachedAvatarData: cachedAvatarData,
                            refreshAvatarData: refreshAvatarData,
                            onAdded: {
                                await loadMembers()
                                await onChanged()
                            }
                        )
                    } label: {
                        Label("Add", systemImage: "person.badge.plus")
                    }
                    .disabled(activeUserID != nil)
                }

                if context.isShared {
                    if let onSaveCopy {
                        Button("Save a copy", systemImage: "doc.on.doc") {
                            Task { await onSaveCopy() }
                        }
                    }
                    Button("Leave plan", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        Task { await leavePlan() }
                    }
                    .disabled(activeUserID != nil)
                }
            }
        }
        .task(id: context.documentID) {
            await loadMembers()
        }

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
            PublishedAuthorIdentityView(
                author: member.user.publishedAuthor,
                secondaryText: member.user.userID == context.currentUserID
                    ? "You · \(member.permission.label)"
                    : member.user.username.map { "@\($0)" },
                avatarSize: 40,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
            Spacer(minLength: 8)

            if context.canManage && member.user.userID != context.currentUserID {
                Menu {
                    ForEach(GeoJSONDocumentPermission.allCases, id: \.rawValue) { permission in
                        Button {
                            Task { await updateMember(member.user.userID, permission: permission) }
                        } label: {
                            if permission == member.permission {
                                Label(permission.label, systemImage: "checkmark")
                            } else {
                                Text(permission.label)
                            }
                        }
                    }
                    Divider()
                    Button("Remove", role: .destructive) {
                        Task { await removeMember(member.user.userID) }
                    }
                } label: {
                    if activeUserID == member.user.userID {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(member.permission.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(member.permission.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func identityRow(user: GeoJSONDocumentMemberUser, trailing: String) -> some View {
        HStack(spacing: 10) {
            PublishedAuthorIdentityView(
                author: user.publishedAuthor,
                secondaryText: user.username.map { "@\($0)" },
                avatarSize: 40,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
            Spacer(minLength: 8)
            Text(trailing)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func displayName(_ user: GeoJSONDocumentMemberUser) -> String {
        user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? user.username
            ?? user.userID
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

    private func updateMember(_ userID: String, permission: GeoJSONDocumentPermission) async {
        activeUserID = userID
        defer { activeUserID = nil }
        do {
            try await dataSource.putDocumentMember(documentID: context.documentID, userID: userID, permission: permission)
            await loadMembers()
            await onChanged()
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
            await onChanged()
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

@MainActor
private struct GeoJSONAddPeopleView: View {
    @Environment(\.dismiss) private var dismiss

    let documentID: String
    let dataSource: GeoJSONCloudAPI
    let excludedUserIDs: Set<String>
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?
    let onAdded: () async -> Void

    @State private var searchQuery = ""
    @State private var searchResults: [GeoJSONUserSearchResult] = []
    @State private var isSearching = false
    @State private var activeUserID: String?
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
    }

    @ViewBuilder
    private func searchResultRow(_ result: GeoJSONUserSearchResult) -> some View {
        HStack(spacing: 10) {
            PublishedAuthorIdentityView(
                author: result.memberUser.publishedAuthor,
                secondaryText: "@\(result.username)",
                avatarSize: 40,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
            Spacer(minLength: 8)
            Menu("Add") {
                ForEach(GeoJSONDocumentPermission.allCases, id: \.rawValue) { permission in
                    Button(permission.label) {
                        Task { await addMember(result.userID, permission: permission) }
                    }
                }
            }
            .disabled(activeUserID != nil)
        }
    }

    private func debouncedSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3 else {
            searchResults = []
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
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            searchResults = []
            errorMessage = "Couldn't search users."
        }
    }

    private func addMember(_ userID: String, permission: GeoJSONDocumentPermission) async {
        activeUserID = userID
        defer { activeUserID = nil }
        do {
            try await dataSource.putDocumentMember(
                documentID: documentID,
                userID: userID,
                permission: permission
            )
            await onAdded()
            dismiss()
        } catch {
            errorMessage = "Couldn't add this person."
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
