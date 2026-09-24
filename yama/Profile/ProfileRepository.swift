import Foundation
import Supabase

private let profileColumns = "id,username,display_name,avatar_path,bio,website_url"
private let profileTable = "profiles"
private let profileAvatarBucket = "avatars"

enum ProfileRepositoryError: Error, Equatable, LocalizedError {
    case usernameTaken
    case reservedUsername
    case profileAlreadyExists
    case invalidProfile
    case missingProfileResponse
    case avatarDownloadFailed(statusCode: Int)

    var errorDescription: String? {
        switch self {
        case .usernameTaken:
            "That username is already taken."
        case .reservedUsername:
            "That username is reserved."
        case .profileAlreadyExists:
            "A profile already exists for this account."
        case .invalidProfile:
            "The profile details are invalid."
        case .missingProfileResponse:
            "The profile response was empty."
        case .avatarDownloadFailed:
            "Unable to load the profile photo."
        }
    }
}

enum ProfileWriteFailureKind: Equatable {
    case usernameTaken
    case reservedUsername
    case profileAlreadyExists
    case invalidProfile
    case other
}

func classifyProfileWriteFailure(
    code: String?,
    message: String?,
    detail: String?
) -> ProfileWriteFailureKind {
    let combined = [message, detail]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()

    if code == "23505",
       combined.contains("profiles_username_unique_idx") ||
        combined.contains("(username)") {
        return .usernameTaken
    }
    if code == "23505" {
        return .profileAlreadyExists
    }
    if code == "23514", combined.contains("username is reserved") {
        return .reservedUsername
    }
    if code == "23514" {
        return .invalidProfile
    }
    return .other
}

private struct ProfileMutationPayload: Encodable {
    let id: String?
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

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let id {
            try container.encode(id, forKey: .id)
        }
        try container.encode(username, forKey: .username)
        if let displayName {
            try container.encode(displayName, forKey: .displayName)
        } else {
            try container.encodeNil(forKey: .displayName)
        }
        if let avatarPath {
            try container.encode(avatarPath, forKey: .avatarPath)
        } else {
            try container.encodeNil(forKey: .avatarPath)
        }
        if let bio {
            try container.encode(bio, forKey: .bio)
        } else {
            try container.encodeNil(forKey: .bio)
        }
        if let websiteURL {
            try container.encode(websiteURL, forKey: .websiteURL)
        } else {
            try container.encodeNil(forKey: .websiteURL)
        }
    }
}

protocol ProfileRemoteDataSource {
    func fetchProfile(userID: String) async throws -> UserProfile?
    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile
    func updateProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile
    func deleteProfile(userID: String) async throws
    func uploadAvatar(path: String, avatar: ProcessedProfileAvatar) async throws
    func deleteAvatar(path: String) async throws
    func downloadAvatar(path: String) async throws -> Data
}

struct SupabaseProfileRemoteDataSource: ProfileRemoteDataSource {
    private let client: SupabaseClient
    private let connectionMonitor: ServerConnectionMonitor?
    private let urlSession: URLSession

    init(
        client: SupabaseClient,
        connectionMonitor: ServerConnectionMonitor?,
        urlSession: URLSession = .shared
    ) {
        self.client = client
        self.connectionMonitor = connectionMonitor
        self.urlSession = urlSession
    }

    func fetchProfile(userID: String) async throws -> UserProfile? {
        let rows: [UserProfile] = try await tracked {
            try await client
                .from(profileTable)
                .select(profileColumns)
                .eq("id", value: userID)
                .limit(1)
                .retry(enabled: false)
                .execute()
                .value
        }
        return rows.first
    }

    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile {
        try await executeProfileWrite {
            let payload = profileMutationPayload(
                userID: userID,
                draft: draft,
                avatarPath: avatarPath,
                includeID: true
            )
            let rows: [UserProfile] = try await tracked {
                try await client
                    .from(profileTable)
                    .insert(payload)
                    .select(profileColumns)
                    .execute()
                    .value
            }
            guard let profile = rows.first else {
                throw ProfileRepositoryError.missingProfileResponse
            }
            return profile
        }
    }

    func updateProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile {
        try await executeProfileWrite {
            let payload = profileMutationPayload(
                userID: userID,
                draft: draft,
                avatarPath: avatarPath,
                includeID: false
            )
            let rows: [UserProfile] = try await tracked {
                try await client
                    .from(profileTable)
                    .update(payload)
                    .eq("id", value: userID)
                    .select(profileColumns)
                    .execute()
                    .value
            }
            guard let profile = rows.first else {
                throw ProfileRepositoryError.missingProfileResponse
            }
            return profile
        }
    }

    func deleteProfile(userID: String) async throws {
        try await tracked {
            _ = try await client
                .from(profileTable)
                .delete()
                .eq("id", value: userID)
                .execute()
        }
    }

    func uploadAvatar(
        path: String,
        avatar: ProcessedProfileAvatar
    ) async throws {
        try await tracked {
            _ = try await client.storage
                .from(profileAvatarBucket)
                .upload(
                    path,
                    data: avatar.data,
                    options: FileOptions(
                        cacheControl: "31536000",
                        contentType: avatar.mimeType,
                        upsert: false
                    )
                )
        }
    }

    func deleteAvatar(path: String) async throws {
        try await tracked {
            _ = try await client.storage
                .from(profileAvatarBucket)
                .remove(paths: [path])
        }
    }

    func downloadAvatar(path: String) async throws -> Data {
        let url = try client.storage
            .from(profileAvatarBucket)
            .getPublicURL(path: path)

        do {
            let (data, response) = try await urlSession.data(from: url)
            connectionMonitor?.reportConnectionSuccess()
            if let httpResponse = response as? HTTPURLResponse,
               !(200..<300).contains(httpResponse.statusCode) {
                throw ProfileRepositoryError.avatarDownloadFailed(
                    statusCode: httpResponse.statusCode
                )
            }
            return data
        } catch {
            if isProfileConnectivityError(error) {
                connectionMonitor?.reportConnectionFailure()
            }
            throw error
        }
    }

    private func executeProfileWrite<T>(
        _ operation: () async throws -> T
    ) async throws -> T {
        do {
            return try await operation()
        } catch let error as PostgrestError {
            switch classifyProfileWriteFailure(
                code: error.code,
                message: error.message,
                detail: error.detail
            ) {
            case .usernameTaken:
                throw ProfileRepositoryError.usernameTaken
            case .reservedUsername:
                throw ProfileRepositoryError.reservedUsername
            case .profileAlreadyExists:
                throw ProfileRepositoryError.profileAlreadyExists
            case .invalidProfile:
                throw ProfileRepositoryError.invalidProfile
            case .other:
                throw error
            }
        }
    }

    private func tracked<T>(
        _ operation: () async throws -> T
    ) async throws -> T {
        do {
            let result = try await operation()
            connectionMonitor?.reportConnectionSuccess()
            return result
        } catch {
            if isProfileConnectivityError(error) {
                connectionMonitor?.reportConnectionFailure()
            }
            throw error
        }
    }
}

protocol ProfileDataRepository {
    func loadCached(userID: String) -> CachedProfileState
    func refresh(userID: String) async throws -> UserProfile?
    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile
    func updateProfile(
        profile: UserProfile,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile
    func deleteProfile(_ profile: UserProfile) async throws
    func cachedAvatarData(path: String?) -> Data?
    func refreshAvatarData(path: String) async throws -> Data
}

struct ProfileRepository: ProfileDataRepository {
    private let remote: any ProfileRemoteDataSource
    private let cacheStore: ProfileCacheStore
    private let avatarCacheStore: ProfileAvatarCacheStore

    init(
        remote: any ProfileRemoteDataSource,
        cacheStore: ProfileCacheStore = ProfileCacheStore(),
        avatarCacheStore: ProfileAvatarCacheStore = ProfileAvatarCacheStore()
    ) {
        self.remote = remote
        self.cacheStore = cacheStore
        self.avatarCacheStore = avatarCacheStore
    }

    func loadCached(userID: String) -> CachedProfileState {
        cacheStore.load(userID: userID)
    }

    func refresh(userID: String) async throws -> UserProfile? {
        let profile = try await remote.fetchProfile(userID: userID)
        if let profile {
            try? cacheStore.saveProfile(profile, userID: userID)
        } else {
            try? cacheStore.saveNoProfile(userID: userID)
        }
        return profile
    }

    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile {
        let normalizedDraft = normalizedProfileDraft(draft)
        let replacement = avatarChange.replacement
        let candidatePath = replacement.map {
            newProfileAvatarPath(
                userID: userID,
                fileExtension: $0.fileExtension
            )
        }

        do {
            if let replacement, let candidatePath {
                try await remote.uploadAvatar(
                    path: candidatePath,
                    avatar: replacement
                )
            }
            let profile = try await remote.createProfile(
                userID: userID,
                draft: normalizedDraft,
                avatarPath: candidatePath
            )
            try? cacheStore.saveProfile(profile, userID: userID)
            if let replacement, let candidatePath {
                try? avatarCacheStore.save(replacement.data, path: candidatePath)
            }
            return profile
        } catch {
            if let candidatePath {
                try? await remote.deleteAvatar(path: candidatePath)
            }
            throw error
        }
    }

    func updateProfile(
        profile: UserProfile,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile {
        let normalizedDraft = normalizedProfileDraft(draft)
        let replacement = avatarChange.replacement
        let candidatePath = replacement.map {
            newProfileAvatarPath(
                userID: profile.id,
                fileExtension: $0.fileExtension
            )
        }

        let nextAvatarPath: String?
        switch avatarChange {
        case .unchanged:
            nextAvatarPath = profile.avatarPath
        case .remove:
            nextAvatarPath = nil
        case .replace:
            nextAvatarPath = candidatePath
        }

        do {
            if let replacement, let candidatePath {
                try await remote.uploadAvatar(
                    path: candidatePath,
                    avatar: replacement
                )
            }

            let updated = try await remote.updateProfile(
                userID: profile.id,
                draft: normalizedDraft,
                avatarPath: nextAvatarPath
            )
            try? cacheStore.saveProfile(updated, userID: profile.id)

            if let replacement, let candidatePath {
                try? avatarCacheStore.save(replacement.data, path: candidatePath)
            }

            if let previousPath = profile.avatarPath,
               previousPath != updated.avatarPath {
                try? await remote.deleteAvatar(path: previousPath)
                try? avatarCacheStore.remove(path: previousPath)
            }
            return updated
        } catch {
            if let candidatePath {
                try? await remote.deleteAvatar(path: candidatePath)
                try? avatarCacheStore.remove(path: candidatePath)
            }
            throw error
        }
    }

    func deleteProfile(_ profile: UserProfile) async throws {
        try await remote.deleteProfile(userID: profile.id)
        try? cacheStore.saveNoProfile(userID: profile.id)
        if let avatarPath = profile.avatarPath {
            try? await remote.deleteAvatar(path: avatarPath)
            try? avatarCacheStore.remove(path: avatarPath)
        }
    }

    func cachedAvatarData(path: String?) -> Data? {
        guard let path, !path.isEmpty else { return nil }
        return avatarCacheStore.load(path: path)
    }

    func refreshAvatarData(path: String) async throws -> Data {
        let data = try await remote.downloadAvatar(path: path)
        try? avatarCacheStore.save(data, path: path)
        return data
    }
}

func newProfileAvatarPath(
    userID: String,
    fileExtension: String
) -> String {
    let normalizedUserID = userID.trimmingCharacters(in: .whitespacesAndNewlines)
    precondition(!normalizedUserID.isEmpty)
    let normalizedExtension = fileExtension
        .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        .lowercased()
    precondition(!normalizedExtension.isEmpty)
    return "\(normalizedUserID)/\(UUID().uuidString.lowercased()).\(normalizedExtension)"
}

func isProfileConnectivityError(_ error: Error) -> Bool {
    if let urlError = error as? URLError {
        return urlError.code != .cancelled
    }
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain &&
        nsError.code != URLError.cancelled.rawValue
}

private func profileMutationPayload(
    userID: String,
    draft: ProfileDraft,
    avatarPath: String?,
    includeID: Bool
) -> ProfileMutationPayload {
    ProfileMutationPayload(
        id: includeID ? userID : nil,
        username: draft.username,
        displayName: profileOptionalString(draft.displayName),
        avatarPath: avatarPath,
        bio: profileOptionalString(draft.bio),
        websiteURL: profileOptionalString(draft.websiteURL)
    )
}

private extension ProfileAvatarChange {
    var replacement: ProcessedProfileAvatar? {
        guard case let .replace(avatar) = self else { return nil }
        return avatar
    }
}
