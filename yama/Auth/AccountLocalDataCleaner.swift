import Foundation

struct AccountLocalDataCleaner {
    private let canvasRepository: CanvasRepository
    private let recordingRepository: RecordingGPXRepository
    private let entitlementsCacheStore: EntitlementsCacheStore
    private let profileCacheStore: ProfileCacheStore
    private let profileAvatarCacheStore: ProfileAvatarCacheStore
    private let subscriptionQueueStore: SubscriptionSyncQueueStore
    private let tutorialProgressStore: TutorialProgressStore
    private let mapSessionStore: any MapSessionStoring

    init(
        canvasRepository: CanvasRepository = CanvasRepository(),
        recordingRepository: RecordingGPXRepository = RecordingGPXRepository(),
        entitlementsCacheStore: EntitlementsCacheStore = EntitlementsCacheStore(),
        profileCacheStore: ProfileCacheStore = ProfileCacheStore(),
        profileAvatarCacheStore: ProfileAvatarCacheStore = ProfileAvatarCacheStore(),
        subscriptionQueueStore: SubscriptionSyncQueueStore = SubscriptionSyncQueueStore(),
        tutorialProgressStore: TutorialProgressStore = TutorialProgressStore(),
        mapSessionStore: any MapSessionStoring
    ) {
        self.canvasRepository = canvasRepository
        self.recordingRepository = recordingRepository
        self.entitlementsCacheStore = entitlementsCacheStore
        self.profileCacheStore = profileCacheStore
        self.profileAvatarCacheStore = profileAvatarCacheStore
        self.subscriptionQueueStore = subscriptionQueueStore
        self.tutorialProgressStore = tutorialProgressStore
        self.mapSessionStore = mapSessionStore
    }

    func clear(userID: String) {
        try? canvasRepository.deleteAllCanvases(userID: userID)
        try? recordingRepository.deleteAllSavedRecordings(userID: userID)
        try? entitlementsCacheStore.remove(userID: userID)
        try? profileCacheStore.remove(userID: userID)
        try? profileAvatarCacheStore.removeAll(userID: userID)
        try? subscriptionQueueStore.removeAll(for: userID)
        TutorialID.allCases.forEach { tutorialProgressStore.reset($0, userID: userID) }
        try? mapSessionStore.saveSnapshot(nil)
    }
}
