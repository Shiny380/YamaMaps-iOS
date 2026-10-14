import Foundation
import Observation

@MainActor
@Observable
final class ProfileScreenModel {
    let user: User

    private(set) var profile: UserProfile?
    private(set) var isProfileKnown = false
    private(set) var isLoading = true
    private(set) var isRefreshing = false
    private(set) var isOffline = false
    private(set) var loadErrorMessage: String?
    private(set) var editor: ProfileEditorState?
    private(set) var isDeleting = false
    private(set) var avatarData: Data?
    private(set) var noticeMessage: String?
    var showDeleteConfirmation = false
    var showDiscardConfirmation = false

    private let repository: any ProfileDataRepository
    private let avatarProcessor: ProfileAvatarProcessor

    @ObservationIgnored
    private var didLoadCache = false
    @ObservationIgnored
    private var avatarDataPath: String?

    init(
        user: User,
        repository: any ProfileDataRepository,
        avatarProcessor: ProfileAvatarProcessor? = nil
    ) {
        self.user = user
        self.repository = repository
        self.avatarProcessor = avatarProcessor ?? ProfileAvatarProcessor()
    }

    var displayedAvatarData: Data? {
        guard let editor else {
            return avatarData
        }
        switch editor.avatarChange {
        case .unchanged:
            return avatarData
        case .remove:
            return nil
        case .replace(let avatar):
            return avatar.data
        }
    }

    var avatarFallbackText: String {
        if let editor {
            if !editor.draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return editor.draft.displayName
            }
            if !editor.draft.username.isEmpty {
                return editor.draft.username
            }
        }
        if let displayName = profile?.displayName, !displayName.isEmpty {
            return displayName
        }
        if let username = profile?.username, !username.isEmpty {
            return username
        }
        if let displayName = user.displayName, !displayName.isEmpty {
            return displayName
        }
        return "Y"
    }

    func applyOfflineState(_ offline: Bool) {
        let wasOffline = isOffline
        isOffline = offline

        if wasOffline, !offline, editor == nil {
            Task { [weak self] in
                await self?.refresh()
            }
        }
    }

    func loadIfNeeded() async {
        if !didLoadCache {
            didLoadCache = true
            applyCachedState(repository.loadCached(userID: user.id))
        }

        if isOffline {
            isLoading = false
            if !isProfileKnown {
                loadErrorMessage = "Profile is unavailable while offline."
            }
            return
        }

        await refresh()
    }

    func refresh() async {
        guard !isOffline,
              !isRefreshing,
              editor == nil else {
            return
        }

        isLoading = !isProfileKnown
        isRefreshing = isProfileKnown
        loadErrorMessage = nil

        do {
            let refreshedProfile = try await repository.refresh(userID: user.id)
            profile = refreshedProfile
            isProfileKnown = true
            isLoading = false
            isRefreshing = false
            loadErrorMessage = nil
            await loadAvatar(for: refreshedProfile, refreshRemote: true)
        } catch {
            isLoading = false
            isRefreshing = false
            if !isProfileKnown {
                loadErrorMessage = "Unable to load profile. Check your connection and try again."
            } else {
                noticeMessage = "Unable to refresh profile. Check your connection and try again."
            }
        }
    }

    func beginCreate() {
        guard !isOffline,
              isProfileKnown,
              profile == nil else {
            return
        }

        let draft = ProfileDraft(
            displayName: user.displayName ?? ""
        )
        editor = ProfileEditorState(
            mode: .create,
            initialDraft: draft,
            draft: draft
        )
        loadErrorMessage = nil
    }

    func beginEdit() {
        guard !isOffline, let profile else { return }
        let draft = profile.draft
        editor = ProfileEditorState(
            mode: .edit,
            initialDraft: draft,
            draft: draft
        )
    }

    func requestCancelEdit() {
        guard let editor, !editor.isSaving else { return }
        if editor.hasChanges {
            showDiscardConfirmation = true
        } else {
            self.editor = nil
        }
    }

    func confirmDiscardEdit() {
        editor = nil
        showDiscardConfirmation = false
    }

    func updateUsername(_ value: String) {
        updateEditableEditor { editor in
            editor.draft.username = normalizeProfileUsernameInput(value)
            editor.fieldErrors.username = nil
            editor.saveErrorMessage = nil
        }
    }

    func updateDisplayName(_ value: String) {
        updateEditableEditor { editor in
            editor.draft.displayName = value
            editor.fieldErrors.displayName = nil
            editor.saveErrorMessage = nil
        }
    }

    func updateBio(_ value: String) {
        updateEditableEditor { editor in
            editor.draft.bio = value
            editor.fieldErrors.bio = nil
            editor.saveErrorMessage = nil
        }
    }

    func updateWebsiteURL(_ value: String) {
        updateEditableEditor { editor in
            editor.draft.websiteURL = value
            editor.fieldErrors.websiteURL = nil
            editor.saveErrorMessage = nil
        }
    }

    func selectAvatar(data: Data) async {
        guard !isOffline,
              !isDeleting,
              editor?.isSaving != true else {
            return
        }

        let processor = avatarProcessor
        do {
            let avatar = try await Task.detached(priority: .userInitiated) {
                try processor.process(data)
            }.value
            updateEditableEditor { editor in
                editor.avatarChange = .replace(avatar)
                editor.saveErrorMessage = nil
            }
        } catch {
            noticeMessage = error.localizedDescription
        }
    }

    func removeAvatar() {
        updateEditableEditor { editor in
            editor.avatarChange = profile?.avatarPath == nil
                ? .unchanged
                : .remove
            editor.saveErrorMessage = nil
        }
    }

    func save() async {
        guard let currentEditor = editor,
              !currentEditor.isSaving else {
            return
        }

        if isOffline {
            editor?.saveErrorMessage = "Profile editing requires a connection."
            return
        }

        let errors = validateProfileDraft(currentEditor.draft)
        guard errors.isValid else {
            editor?.fieldErrors = errors
            editor?.saveErrorMessage = nil
            return
        }

        editor?.isSaving = true
        editor?.fieldErrors = ProfileFieldErrors()
        editor?.saveErrorMessage = nil

        do {
            let savedProfile: UserProfile
            switch currentEditor.mode {
            case .create:
                savedProfile = try await repository.createProfile(
                    userID: user.id,
                    draft: currentEditor.draft,
                    avatarChange: currentEditor.avatarChange
                )
            case .edit:
                guard let profile else {
                    throw ProfileRepositoryError.missingProfileResponse
                }
                savedProfile = try await repository.updateProfile(
                    profile: profile,
                    draft: currentEditor.draft,
                    avatarChange: currentEditor.avatarChange
                )
            }

            profile = savedProfile
            isProfileKnown = true
            editor = nil
            showDiscardConfirmation = false
            loadErrorMessage = nil
            await loadAvatar(for: savedProfile, refreshRemote: false)
            noticeMessage = nil
        } catch {
            handleSaveFailure(error)
        }
    }

    func requestDeleteProfile() {
        guard profile != nil,
              !isOffline,
              !isDeleting else {
            return
        }
        showDeleteConfirmation = true
    }

    func confirmDeleteProfile() async {
        showDeleteConfirmation = false
        guard let profile,
              !isOffline,
              !isDeleting else {
            return
        }
        isDeleting = true
        defer { isDeleting = false }

        do {
            try await repository.deleteProfile(profile)
            self.profile = nil
            isProfileKnown = true
            editor = nil
            avatarData = nil
            avatarDataPath = nil
            noticeMessage = nil
        } catch {
            noticeMessage = "Unable to delete profile. Check your connection and try again."
        }
    }

    func showNotice(_ message: String) {
        noticeMessage = message
    }

    func clearNotice() {
        noticeMessage = nil
    }

    private func applyCachedState(_ state: CachedProfileState) {
        switch state {
        case .unknown:
            break
        case .noProfile:
            profile = nil
            isProfileKnown = true
            isLoading = false
            loadErrorMessage = nil
            avatarData = nil
            avatarDataPath = nil
        case .profile(let profile):
            self.profile = profile
            isProfileKnown = true
            isLoading = false
            loadErrorMessage = nil
            loadCachedAvatar(for: profile)
        }
    }

    private func loadCachedAvatar(for profile: UserProfile) {
        guard let path = profile.avatarPath else {
            avatarData = nil
            avatarDataPath = nil
            return
        }

        if avatarDataPath != path {
            avatarData = repository.cachedAvatarData(path: path)
            avatarDataPath = path
        }
    }

    private func loadAvatar(
        for profile: UserProfile?,
        refreshRemote: Bool
    ) async {
        guard let profile,
              let path = profile.avatarPath else {
            avatarData = nil
            avatarDataPath = nil
            return
        }

        loadCachedAvatar(for: profile)
        guard refreshRemote, !isOffline else { return }

        if let refreshed = try? await repository.refreshAvatarData(path: path),
           self.profile?.avatarPath == path {
            avatarData = refreshed
            avatarDataPath = path
        }
    }

    private func handleSaveFailure(_ error: Error) {
        editor?.isSaving = false

        guard let profileError = error as? ProfileRepositoryError else {
            editor?.saveErrorMessage =
                "Unable to save profile. Check your connection and try again."
            return
        }

        switch profileError {
        case .usernameTaken:
            editor?.fieldErrors.username = profileError.errorDescription
        case .reservedUsername:
            editor?.fieldErrors.username = profileError.errorDescription
        case .profileAlreadyExists, .invalidProfile:
            editor?.saveErrorMessage = profileError.errorDescription
        case .missingProfileResponse, .avatarDownloadFailed:
            editor?.saveErrorMessage =
                "Unable to save profile. Check your connection and try again."
        }
    }

    private func updateEditableEditor(
        _ update: (inout ProfileEditorState) -> Void
    ) {
        guard !isOffline,
              !isDeleting,
              var editor,
              !editor.isSaving else {
            return
        }
        update(&editor)
        self.editor = editor
    }
}
