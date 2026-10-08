import PhotosUI
import SwiftUI
import UIKit

@MainActor
struct ProfileScreenView: View {
    @Bindable var model: ProfileScreenModel
    let isOffline: Bool
    let onOpenSettings: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isAvatarProcessing = false
    @State private var isAvatarPreviewPresented = false
    @State private var avatarCropSource: ProfileAvatarCropSource?

    var body: some View {
        Group {
            if let editor = model.editor {
                editorContent(editor)
            } else {
                profileContent
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.editor != nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        model.requestCancelEdit()
                    }
                    .disabled(model.editor?.isSaving == true)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        Task { await model.save() }
                    }
                    .disabled(!editingEnabled)
                }
            } else {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.profile != nil {
                        Button {
                            model.beginEdit()
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .accessibilityLabel("Edit profile")
                        .disabled(isOffline || model.isDeleting)
                    }

                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
        }
        .task {
            model.applyOfflineState(isOffline)
            await model.loadIfNeeded()
        }
        .onChange(of: isOffline) { _, offline in
            model.applyOfflineState(offline)
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                isAvatarProcessing = true
                defer {
                    isAvatarProcessing = false
                    selectedPhotoItem = nil
                }

                do {
                    guard let data = try await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        model.showNotice("Unable to read the selected image.")
                        return
                    }
                    avatarCropSource = ProfileAvatarCropSource(image: image)
                } catch {
                    model.showNotice("Unable to read the selected image.")
                }
            }
        }
        .confirmationDialog(
            "Delete your profile?",
            isPresented: $model.showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete profile", role: .destructive) {
                Task { await model.confirmDeleteProfile() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Your Yama account, saved maps and activities will not be deleted. " +
                    "Your Yama profile will be removed."
            )
        }
        .confirmationDialog(
            "Discard changes?",
            isPresented: $model.showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                model.confirmDiscardEdit()
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your unsaved profile changes will be lost.")
        }
        .alert(
            "Profile",
            isPresented: noticeBinding
        ) {
            Button("OK") {
                model.clearNotice()
            }
        } message: {
            Text(model.noticeMessage ?? "")
        }
        .fullScreenCover(isPresented: $isAvatarPreviewPresented) {
            if let data = model.displayedAvatarData {
                ProfileAvatarPreviewView(
                    data: data,
                    onDismiss: { isAvatarPreviewPresented = false }
                )
            }
        }
        .fullScreenCover(item: $avatarCropSource) { source in
            ProfileAvatarCropView(
                image: source.image,
                onCropped: { croppedImage in
                    avatarCropSource = nil
                    guard let data = croppedImage.jpegData(compressionQuality: 1) else {
                        model.showNotice("Unable to process the cropped image.")
                        return
                    }
                    Task {
                        isAvatarProcessing = true
                        defer { isAvatarProcessing = false }
                        await model.selectAvatar(data: data)
                    }
                },
                onCancel: {
                    avatarCropSource = nil
                },
                onFailure: {
                    avatarCropSource = nil
                    model.showNotice("Unable to crop the selected image.")
                }
            )
        }
    }

    private var navigationTitle: String {
        switch model.editor?.mode {
        case .create:
            "Create profile"
        case .edit:
            "Edit profile"
        case nil:
            "Profile"
        }
    }

    private var editingEnabled: Bool {
        !isOffline &&
            model.editor?.isSaving != true &&
            !isAvatarProcessing &&
            !model.isDeleting
    }

    private var noticeBinding: Binding<Bool> {
        Binding(
            get: { model.noticeMessage != nil },
            set: { if !$0 { model.clearNotice() } }
        )
    }

    @ViewBuilder
    private var profileContent: some View {
        if model.isLoading && !model.isProfileKnown {
            ProgressView("Loading profile…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let profile = model.profile {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProfileDetailsView(
                        profile: profile,
                        avatarData: model.displayedAvatarData,
                        avatarFallbackText: model.avatarFallbackText,
                        accountEmail: model.user.email,
                        onAvatarTap: model.displayedAvatarData == nil
                            ? nil
                            : { isAvatarPreviewPresented = true },
                        onWebsiteTap: { website in
                            if let url = profileExternalURL(website) {
                                openURL(url)
                            }
                        }
                    )

                    if isOffline {
                        ProfileOfflineNotice()
                    }

                    if model.isDeleting {
                        ProgressView("Deleting profile…")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .refreshable {
                await model.refresh()
            }
        } else if model.isProfileKnown {
            ScrollView {
                VStack(spacing: 12) {
                    ProfileAvatarView(
                        data: nil,
                        fallbackText: model.avatarFallbackText,
                        size: 96
                    )

                    if let displayName = model.user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !displayName.isEmpty {
                        Text(displayName)
                            .font(.title2.bold())
                    }

                    if let email = model.user.email?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !email.isEmpty {
                        Text(email)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    Text("No public profile")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    if isOffline {
                        ProfileOfflineNotice()
                    }

                    Button("Create profile") {
                        model.beginCreate()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isOffline)
                    .padding(.top, 4)
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        } else {
            ContentUnavailableView {
                Label("Profile unavailable", systemImage: "wifi.slash")
            } description: {
                Text(model.loadErrorMessage ?? "Unable to load profile.")
            } actions: {
                if isOffline {
                    ProfileOfflineNotice()
                } else {
                    Button("Retry") {
                        Task { await model.refresh() }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func editorContent(_ editor: ProfileEditorState) -> some View {
        let avatarProcessing = isAvatarProcessing

        return Form {
            if isOffline {
                Section {
                    ProfileOfflineNotice()
                }
            }

            Section("Photo") {
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            ProfileAvatarView(
                                data: model.displayedAvatarData,
                                fallbackText: model.avatarFallbackText,
                                size: 104
                            )

                            PhotosPicker(
                                selection: $selectedPhotoItem,
                                matching: .images
                            ) {
                                Group {
                                    if avatarProcessing {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "pencil")
                                            .font(.caption.bold())
                                    }
                                }
                                .frame(width: 34, height: 34)
                                .background(.regularMaterial, in: Circle())
                            }
                            .accessibilityLabel(
                                model.displayedAvatarData == nil
                                    ? "Add profile photo"
                                    : "Change profile photo"
                            )
                            .buttonStyle(.plain)
                            .contentShape(Circle())
                            .disabled(!editingEnabled)
                        }

                        if model.displayedAvatarData != nil {
                            Button("Remove photo", role: .destructive) {
                                model.removeAvatar()
                            }
                            .buttonStyle(.borderless)
                            .disabled(!editingEnabled)
                        }
                    }
                    Spacer()
                }
            }

            Section {
                TextField(
                    "Username",
                    text: Binding(
                        get: { model.editor?.draft.username ?? "" },
                        set: model.updateUsername
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(!editingEnabled)

                if let error = model.editor?.fieldErrors.username {
                    ProfileFieldErrorText(error)
                } else {
                    Text("3–30 lowercase letters, numbers or underscores.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField(
                    "Display name (optional)",
                    text: Binding(
                        get: { model.editor?.draft.displayName ?? "" },
                        set: model.updateDisplayName
                    )
                )
                .disabled(!editingEnabled)

                ProfileFieldFooter(
                    error: model.editor?.fieldErrors.displayName,
                    count: profileCharacterCount(model.editor?.draft.displayName ?? ""),
                    maximum: profileDisplayNameMaxLength
                )
            }

            Section("Bio") {
                TextEditor(
                    text: Binding(
                        get: { model.editor?.draft.bio ?? "" },
                        set: model.updateBio
                    )
                )
                .frame(minHeight: 100)
                .disabled(!editingEnabled)

                ProfileFieldFooter(
                    error: model.editor?.fieldErrors.bio,
                    count: profileCharacterCount(model.editor?.draft.bio ?? ""),
                    maximum: profileBioMaxLength
                )
            }

            Section("Website") {
                TextField(
                    "Website (optional)",
                    text: Binding(
                        get: { model.editor?.draft.websiteURL ?? "" },
                        set: model.updateWebsiteURL
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .disabled(!editingEnabled)

                ProfileFieldFooter(
                    error: model.editor?.fieldErrors.websiteURL,
                    count: profileCharacterCount(model.editor?.draft.websiteURL ?? ""),
                    maximum: profileWebsiteMaxLength
                )
            }

            if let saveError = model.editor?.saveErrorMessage {
                Section {
                    ProfileFieldErrorText(saveError)
                }
            }

            if model.editor?.isSaving == true {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Saving profile…")
                        Spacer()
                    }
                }
            }

            if editor.mode == .edit {
                Section {
                    Button("Delete profile", role: .destructive) {
                        model.requestDeleteProfile()
                    }
                    .disabled(!editingEnabled)

                    if model.isDeleting {
                        ProgressView("Deleting profile…")
                    }
                }
            }
        }
    }
}

private struct ProfileDetailsView: View {
    let profile: UserProfile
    let avatarData: Data?
    let avatarFallbackText: String
    let accountEmail: String?
    let onAvatarTap: (() -> Void)?
    let onWebsiteTap: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 18) {
                Group {
                    if let onAvatarTap {
                        ProfileAvatarView(
                            data: avatarData,
                            fallbackText: avatarFallbackText,
                            size: 96
                        )
                        .contentShape(Circle())
                        .onTapGesture(perform: onAvatarTap)
                    } else {
                        ProfileAvatarView(
                            data: avatarData,
                            fallbackText: avatarFallbackText,
                            size: 96
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    if let displayName = profile.displayName,
                       !displayName.isEmpty {
                        Text(displayName)
                            .font(.title2.bold())
                    }

                    Text("@\(profile.username)")
                        .font(
                            profile.displayName?.isEmpty == false
                                ? .body
                                : .title2
                        )
                        .foregroundStyle(.secondary)

                    if let email = accountEmail?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !email.isEmpty {
                        Text(email)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let bio = profile.bio, !bio.isEmpty {
                ExpandableProfileBio(text: bio)
                    .id(bio)
            }

            if let website = profile.websiteURL,
               !website.isEmpty {
                Button {
                    onWebsiteTap(website)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                        Text(website)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

@MainActor
struct PublicProfileSheetView: View {
    let userID: String
    let repository: any ProfileDataRepository

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var profile: UserProfile?
    @State private var avatarData: Data?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isAvatarPreviewPresented = false
    @State private var reloadID = 0

    var body: some View {
        NavigationStack {
            Group {
                if let profile {
                    ScrollView {
                        ProfileDetailsView(
                            profile: profile,
                            avatarData: avatarData,
                            avatarFallbackText: profile.displayName?.isEmpty == false
                                ? (profile.displayName ?? profile.username)
                                : profile.username,
                            accountEmail: nil,
                            onAvatarTap: avatarData == nil
                                ? nil
                                : { isAvatarPreviewPresented = true },
                            onWebsiteTap: { website in
                                if let url = profileExternalURL(website) {
                                    openURL(url)
                                }
                            }
                        )
                        .padding(24)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                } else if isLoading {
                    ProgressView("Loading profile…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView {
                        Label("Profile unavailable", systemImage: "person.crop.circle")
                    } description: {
                        Text(loadError ?? "Unable to load this profile.")
                    } actions: {
                        Button("Retry") {
                            reloadID += 1
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .task(id: "\(userID)|\(reloadID)") {
            await loadProfile()
        }
        .fullScreenCover(isPresented: $isAvatarPreviewPresented) {
            if let avatarData {
                ProfileAvatarPreviewView(
                    data: avatarData,
                    onDismiss: { isAvatarPreviewPresented = false }
                )
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadProfile() async {
        isLoading = true
        loadError = nil

        if case let .profile(cachedProfile) = repository.loadCached(userID: userID) {
            profile = cachedProfile
            await loadAvatar(for: cachedProfile)
        }

        do {
            guard let refreshedProfile = try await repository.refresh(userID: userID) else {
                profile = nil
                avatarData = nil
                loadError = "This profile is no longer available."
                isLoading = false
                return
            }
            profile = refreshedProfile
            await loadAvatar(for: refreshedProfile)
        } catch {
            if profile == nil {
                loadError = "Unable to load this profile."
            }
        }

        isLoading = false
    }

    private func loadAvatar(for profile: UserProfile) async {
        guard let path = profile.avatarPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else {
            avatarData = nil
            return
        }

        if let cached = repository.cachedAvatarData(path: path) {
            avatarData = cached
        } else {
            avatarData = nil
        }

        do {
            avatarData = try await repository.refreshAvatarData(path: path)
        } catch {
            // Keep any cached avatar already shown.
        }
    }
}

private struct ExpandableProfileBio: View {
    let text: String

    @State private var isExpanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    private var isTruncated: Bool {
        fullHeight > collapsedHeight + 0.5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.body)
                .lineLimit(isExpanded ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        Text(text)
                            .font(.body)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden()
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(
                                        key: CollapsedBioHeightKey.self,
                                        value: geometry.size.height
                                    )
                                }
                            }

                        Text(text)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden()
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(
                                        key: FullBioHeightKey.self,
                                        value: geometry.size.height
                                    )
                                }
                            }
                    }
                }

            if isTruncated {
                Button(isExpanded ? "Show less" : "Show more") {
                    isExpanded.toggle()
                }
                .font(.callout)
            }
        }
        .onPreferenceChange(CollapsedBioHeightKey.self) {
            collapsedHeight = $0
        }
        .onPreferenceChange(FullBioHeightKey.self) {
            fullHeight = $0
        }
    }
}

private struct CollapsedBioHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct FullBioHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ProfileOfflineNotice: View {
    var body: some View {
        Text("Profile editing requires a connection.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

private struct ProfileFieldFooter: View {
    let error: String?
    let count: Int
    let maximum: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let error {
                ProfileFieldErrorText(error)
            }
            Spacer()
            Text("\(count) / \(maximum)")
                .font(.caption)
                .foregroundStyle(count > maximum ? Color.red : Color.secondary)
        }
    }
}

private struct ProfileFieldErrorText: View {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.red)
    }
}

private struct ProfileAvatarCropSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ProfileAvatarPreviewView: View {
    let data: Data
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)

            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(20)
            }

            VStack {
                HStack {
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close profile photo")
                }
                Spacer()
            }
            .padding()
        }
    }
}

struct ProfileAvatarView: View {
    let data: Data?
    let fallbackText: String
    let size: CGFloat

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.secondary.opacity(0.16)
                    Text(profileInitials(fallbackText))
                        .font(.title2.bold())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityLabel("Profile photo")
    }
}

func profileInitials(_ value: String) -> String {
    let components = value
        .split(whereSeparator: { $0.isWhitespace })
        .prefix(2)

    let initials = components.compactMap { component in
        component.first.map { String($0).uppercased() }
    }
    .joined()

    return initials.isEmpty ? "Y" : initials
}
