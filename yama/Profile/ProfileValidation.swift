import Foundation

let profileUsernameMinLength = 3
let profileUsernameMaxLength = 30
let profileDisplayNameMaxLength = 50
let profileBioMaxLength = 250
let profileWebsiteMaxLength = 250

func normalizeProfileUsernameInput(_ value: String) -> String {
    let filtered = value.lowercased().filter { character in
        character == "_" ||
            ("a"..."z").contains(character) ||
            ("0"..."9").contains(character)
    }
    return String(filtered.prefix(profileUsernameMaxLength))
}

func validateProfileDraft(_ draft: ProfileDraft) -> ProfileFieldErrors {
    let username = draft.username.trimmingCharacters(in: .whitespacesAndNewlines)
    let usernameError: String?
    switch username.count {
    case ..<profileUsernameMinLength:
        usernameError = "Username must be at least \(profileUsernameMinLength) characters."
    case (profileUsernameMaxLength + 1)...:
        usernameError = "Username must be at most \(profileUsernameMaxLength) characters."
    default:
        usernameError = username.allSatisfy { character in
            character == "_" ||
                ("a"..."z").contains(character) ||
                ("0"..."9").contains(character)
        }
            ? nil
            : "Use lowercase letters, numbers and underscores only."
    }

    return ProfileFieldErrors(
        username: usernameError,
        displayName: profileMaxLengthError(
            draft.displayName,
            maxLength: profileDisplayNameMaxLength,
            label: "Display name"
        ),
        bio: profileMaxLengthError(
            draft.bio,
            maxLength: profileBioMaxLength,
            label: "Bio"
        ),
        websiteURL: profileMaxLengthError(
            draft.websiteURL,
            maxLength: profileWebsiteMaxLength,
            label: "Website"
        )
    )
}

func normalizedProfileDraft(_ draft: ProfileDraft) -> ProfileDraft {
    ProfileDraft(
        username: draft.username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        displayName: draft.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
        bio: draft.bio.trimmingCharacters(in: .whitespacesAndNewlines),
        websiteURL: draft.websiteURL.trimmingCharacters(in: .whitespacesAndNewlines)
    )
}

func profileCharacterCount(_ value: String) -> Int {
    value.unicodeScalars.count
}

func profileOptionalString(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

func profileExternalURL(_ rawValue: String) -> URL? {
    let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    guard let components = URLComponents(string: candidate),
          let scheme = components.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let host = components.host,
          !host.isEmpty else {
        return nil
    }
    return components.url
}

private func profileMaxLengthError(
    _ value: String,
    maxLength: Int,
    label: String
) -> String? {
    profileCharacterCount(value) > maxLength
        ? "\(label) must be at most \(maxLength) characters."
        : nil
}
