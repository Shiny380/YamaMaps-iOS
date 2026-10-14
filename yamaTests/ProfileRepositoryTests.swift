import Foundation
import Testing
@testable import yama

@MainActor
struct ProfileRepositoryTests {
    @Test func updateReplacesAvatarAndDeletesPreviousObject() async throws {
        let remote = ProfileRemoteDataSourceStub()
        let temp = temporaryDirectory()
        let repository = ProfileRepository(
            remote: remote,
            cacheStore: ProfileCacheStore(storage: ProfileCacheStoreTestStorage()),
            avatarCacheStore: ProfileAvatarCacheStore(directoryURL: temp)
        )
        let existing = profile(avatarPath: "user-1/old.jpg")
        let avatar = processedAvatar()

        let updated = try await repository.updateProfile(
            profile: existing,
            draft: ProfileDraft(
                username: "dan",
                displayName: "Updated",
                bio: "",
                websiteURL: ""
            ),
            avatarChange: .replace(avatar)
        )

        #expect(updated.displayName == "Updated")
        #expect(remote.uploadedPaths.count == 1)
        #expect(updated.avatarPath == remote.uploadedPaths.first)
        #expect(updated.avatarPath?.hasPrefix("user-1/") == true)
        #expect(updated.avatarPath?.hasSuffix(".jpg") == true)
        #expect(remote.deletedPaths == ["user-1/old.jpg"])
    }

    @Test func failedUpdateDeletesCandidateAndKeepsPreviousObject() async {
        let remote = ProfileRemoteDataSourceStub()
        remote.updateError = TestFailure.expected
        let repository = ProfileRepository(
            remote: remote,
            cacheStore: ProfileCacheStore(storage: ProfileCacheStoreTestStorage()),
            avatarCacheStore: ProfileAvatarCacheStore(directoryURL: temporaryDirectory())
        )
        let existing = profile(avatarPath: "user-1/old.jpg")

        await #expect(throws: TestFailure.expected) {
            _ = try await repository.updateProfile(
                profile: existing,
                draft: existing.draft,
                avatarChange: .replace(processedAvatar())
            )
        }

        #expect(remote.uploadedPaths.count == 1)
        #expect(remote.deletedPaths == remote.uploadedPaths)
        #expect(!remote.deletedPaths.contains("user-1/old.jpg"))
    }

    @Test func removeAvatarClearsPointerThenDeletesPreviousObject() async throws {
        let remote = ProfileRemoteDataSourceStub()
        let repository = ProfileRepository(
            remote: remote,
            cacheStore: ProfileCacheStore(storage: ProfileCacheStoreTestStorage()),
            avatarCacheStore: ProfileAvatarCacheStore(directoryURL: temporaryDirectory())
        )
        let existing = profile(avatarPath: "user-1/old.jpg")

        let updated = try await repository.updateProfile(
            profile: existing,
            draft: existing.draft,
            avatarChange: .remove
        )

        #expect(updated.avatarPath == nil)
        #expect(remote.deletedPaths == ["user-1/old.jpg"])
    }

    @Test func failedCreateCleansUploadedCandidate() async {
        let remote = ProfileRemoteDataSourceStub()
        remote.createError = TestFailure.expected
        let repository = ProfileRepository(
            remote: remote,
            cacheStore: ProfileCacheStore(storage: ProfileCacheStoreTestStorage()),
            avatarCacheStore: ProfileAvatarCacheStore(directoryURL: temporaryDirectory())
        )

        await #expect(throws: TestFailure.expected) {
            _ = try await repository.createProfile(
                userID: "user-1",
                draft: ProfileDraft(username: "dan"),
                avatarChange: .replace(processedAvatar())
            )
        }

        #expect(remote.uploadedPaths.count == 1)
        #expect(remote.deletedPaths == remote.uploadedPaths)
    }

    @Test func postgresConstraintClassificationMapsExpectedProfileErrors() {
        #expect(
            classifyProfileWriteFailure(
                code: "23505",
                message: "duplicate key violates profiles_username_unique_idx",
                detail: "Key (username)=(dan) already exists"
            ) == .usernameTaken
        )
        #expect(
            classifyProfileWriteFailure(
                code: "23514",
                message: "username is reserved",
                detail: nil
            ) == .reservedUsername
        )
    }

    private func profile(avatarPath: String?) -> UserProfile {
        UserProfile(
            id: "user-1",
            username: "dan",
            displayName: "Dan",
            avatarPath: avatarPath,
            bio: nil,
            websiteURL: nil
        )
    }

    private func processedAvatar() -> ProcessedProfileAvatar {
        ProcessedProfileAvatar(
            data: Data([1, 2, 3]),
            mimeType: "image/jpeg",
            fileExtension: "jpg"
        )
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }
}

@MainActor
private final class ProfileRemoteDataSourceStub: ProfileRemoteDataSource {
    var uploadedPaths: [String] = []
    var deletedPaths: [String] = []
    var createError: TestFailure?
    var updateError: TestFailure?

    func fetchProfile(userID: String) async throws -> UserProfile? {
        nil
    }

    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile {
        if let createError { throw createError }
        return UserProfile(
            id: userID,
            username: draft.username,
            displayName: profileOptionalString(draft.displayName),
            avatarPath: avatarPath,
            bio: profileOptionalString(draft.bio),
            websiteURL: profileOptionalString(draft.websiteURL)
        )
    }

    func updateProfile(
        userID: String,
        draft: ProfileDraft,
        avatarPath: String?
    ) async throws -> UserProfile {
        if let updateError { throw updateError }
        return UserProfile(
            id: userID,
            username: draft.username,
            displayName: profileOptionalString(draft.displayName),
            avatarPath: avatarPath,
            bio: profileOptionalString(draft.bio),
            websiteURL: profileOptionalString(draft.websiteURL)
        )
    }

    func deleteProfile(userID: String) async throws {}

    func uploadAvatar(
        path: String,
        avatar: ProcessedProfileAvatar
    ) async throws {
        uploadedPaths.append(path)
    }

    func deleteAvatar(path: String) async throws {
        deletedPaths.append(path)
    }

    func downloadAvatar(path: String) async throws -> Data {
        Data([1, 2, 3])
    }
}

private final class ProfileCacheStoreTestStorage: ProfileCacheKeyValueStoring {
    private var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}

private enum TestFailure: Error, Equatable {
    case expected
}
