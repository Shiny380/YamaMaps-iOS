import Foundation
import Testing
@testable import yama

@MainActor
struct ProfileScreenModelTests {
    @Test func cachedNoProfileCanCreateAndSaveProfile() async {
        let repository = ProfileScreenModelRepositoryStub(
            cachedState: .noProfile,
            refreshedProfile: nil
        )
        let model = ProfileScreenModel(
            user: User(id: "user-1", displayName: "Daniel", email: "dan@example.com"),
            repository: repository
        )

        await model.loadIfNeeded()
        #expect(model.isProfileKnown)
        #expect(model.profile == nil)

        model.beginCreate()
        #expect(model.editor?.draft.displayName == "Daniel")

        model.updateUsername("Dan_123")
        model.updateDisplayName("Daniel")
        await model.save()

        #expect(repository.createCallCount == 1)
        #expect(model.profile?.username == "dan_123")
        #expect(model.profile?.displayName == "Daniel")
        #expect(model.editor == nil)
    }

    @Test func offlineStatePreventsStartingProfileCreation() async {
        let repository = ProfileScreenModelRepositoryStub(
            cachedState: .noProfile,
            refreshedProfile: nil
        )
        let model = ProfileScreenModel(
            user: User(id: "user-1", displayName: nil, email: nil),
            repository: repository
        )

        model.applyOfflineState(true)
        await model.loadIfNeeded()
        model.beginCreate()

        #expect(model.isProfileKnown)
        #expect(model.editor == nil)
        #expect(repository.refreshCallCount == 0)
    }

    @Test func invalidDraftDoesNotWriteProfile() async {
        let repository = ProfileScreenModelRepositoryStub(
            cachedState: .noProfile,
            refreshedProfile: nil
        )
        let model = ProfileScreenModel(
            user: User(id: "user-1", displayName: nil, email: nil),
            repository: repository
        )

        await model.loadIfNeeded()
        model.beginCreate()
        model.updateUsername("ab")
        await model.save()

        #expect(repository.createCallCount == 0)
        #expect(model.editor?.fieldErrors.username != nil)
        #expect(model.editor?.isSaving == false)
    }
}

@MainActor
private final class ProfileScreenModelRepositoryStub: ProfileDataRepository {
    let cachedState: CachedProfileState
    var refreshedProfile: UserProfile?
    var refreshCallCount = 0
    var createCallCount = 0

    init(
        cachedState: CachedProfileState,
        refreshedProfile: UserProfile?
    ) {
        self.cachedState = cachedState
        self.refreshedProfile = refreshedProfile
    }

    func loadCached(userID: String) -> CachedProfileState {
        cachedState
    }

    func refresh(userID: String) async throws -> UserProfile? {
        refreshCallCount += 1
        return refreshedProfile
    }

    func createProfile(
        userID: String,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile {
        createCallCount += 1
        let normalized = normalizedProfileDraft(draft)
        return UserProfile(
            id: userID,
            username: normalized.username,
            displayName: profileOptionalString(normalized.displayName),
            avatarPath: nil,
            bio: profileOptionalString(normalized.bio),
            websiteURL: profileOptionalString(normalized.websiteURL)
        )
    }

    func updateProfile(
        profile: UserProfile,
        draft: ProfileDraft,
        avatarChange: ProfileAvatarChange
    ) async throws -> UserProfile {
        profile
    }

    func deleteProfile(_ profile: UserProfile) async throws {}

    func cachedAvatarData(path: String?) -> Data? {
        nil
    }

    func refreshAvatarData(path: String) async throws -> Data {
        Data()
    }
}
