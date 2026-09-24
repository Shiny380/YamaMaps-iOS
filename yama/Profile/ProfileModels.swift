import Foundation

struct UserProfile: Codable, Equatable, Sendable {
    let id: String
    let username: String
    let displayName: String?
    let avatarPath: String?
    let bio: String?
    let websiteURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case bio
        case websiteURL = "website_url"
    }
}

struct ProfileDraft: Equatable, Sendable {
    var username = ""
    var displayName = ""
    var bio = ""
    var websiteURL = ""
}

struct ProfileFieldErrors: Equatable, Sendable {
    var username: String?
    var displayName: String?
    var bio: String?
    var websiteURL: String?

    var isValid: Bool {
        username == nil &&
            displayName == nil &&
            bio == nil &&
            websiteURL == nil
    }
}

nonisolated struct ProcessedProfileAvatar: Equatable, Sendable {
    let data: Data
    let mimeType: String
    let fileExtension: String
}

enum ProfileAvatarChange: Equatable, Sendable {
    case unchanged
    case remove
    case replace(ProcessedProfileAvatar)
}

enum ProfileEditorMode: Equatable, Sendable {
    case create
    case edit
}

struct ProfileEditorState: Equatable, Sendable {
    let mode: ProfileEditorMode
    let initialDraft: ProfileDraft
    var draft: ProfileDraft
    var fieldErrors = ProfileFieldErrors()
    var avatarChange: ProfileAvatarChange = .unchanged
    var isSaving = false
    var saveErrorMessage: String?

    var hasChanges: Bool {
        draft != initialDraft || avatarChange != .unchanged
    }
}

extension UserProfile {
    var draft: ProfileDraft {
        ProfileDraft(
            username: username,
            displayName: displayName ?? "",
            bio: bio ?? "",
            websiteURL: websiteURL ?? ""
        )
    }
}
