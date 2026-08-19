import Foundation
import Observation

@MainActor
@Observable
final class EntitlementsStore {
    private let repository: EntitlementsRepository
    private let userID: String?
    private let cacheStore: EntitlementsCacheStore?
    private let refreshInterval: TimeInterval
    private let now: () -> Date
    private var refreshTask: Task<Bool, Never>?
    private var refreshGeneration = 0

    private(set) var current = UserEntitlements.free
    private(set) var isLoading = false
    private(set) var lastErrorMessage: String?
    private(set) var lastFetchedAt: Date?

    init(
        repository: EntitlementsRepository,
        userID: String? = nil,
        cacheStore: EntitlementsCacheStore? = nil,
        refreshInterval: TimeInterval = 300,
        now: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.userID = userID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.cacheStore = cacheStore
        self.refreshInterval = refreshInterval
        self.now = now
        if let userID = self.userID, let cacheStore {
            current = cacheStore.load(userID: userID, now: now())
        }
    }

    convenience init(
        userID: String? = nil,
        cacheStore: EntitlementsCacheStore? = nil,
        refreshInterval: TimeInterval = 300,
        now: @escaping () -> Date = Date.init
    ) {
        self.init(
            repository: EntitlementsRepository(
                client: SharedAuthenticatedHTTPClient(
                    authRepository: SupabaseAuthRepository(unauthorizedNotifier: UnauthorizedNotifier())
                )
            ),
            userID: userID,
            cacheStore: cacheStore,
            refreshInterval: refreshInterval,
            now: now
        )
    }

    @discardableResult
    func refresh() async -> Bool {
        if let refreshTask {
            return await refreshTask.value
        }

        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true
        lastErrorMessage = nil
        let task = Task { [weak self] in
            guard let self else {
                return false
            }
            defer {
                if self.refreshGeneration == generation {
                    self.isLoading = false
                    self.refreshTask = nil
                }
            }

            do {
                let next = try await self.repository.fetchCurrentUserEntitlements()
                guard self.refreshGeneration == generation else {
                    return false
                }
                let didChange = self.current != next
                self.current = next
                let fetchedAt = self.now()
                self.lastFetchedAt = fetchedAt
                if let userID = self.userID, let cacheStore = self.cacheStore {
                    try? cacheStore.save(next, userID: userID, fetchedAt: fetchedAt)
                }
                return didChange
            } catch {
                guard self.refreshGeneration == generation else {
                    return false
                }
                self.lastErrorMessage = resolveEntitlementsErrorMessage(error)
                return false
            }
        }
        refreshTask = task
        return await task.value
    }

    @discardableResult
    func applyVerifiedEntitlements(_ entitlements: UserEntitlements) -> Bool {
        let didChange = current != entitlements
        current = entitlements
        let fetchedAt = now()
        lastFetchedAt = fetchedAt
        lastErrorMessage = nil
        if let userID, let cacheStore {
            try? cacheStore.save(entitlements, userID: userID, fetchedAt: fetchedAt)
        }
        return didChange
    }

    @discardableResult
    func refreshIfNeeded() async -> Bool {
        guard shouldRefresh else {
            return false
        }
        return await refresh()
    }

    func clear() {
        refreshGeneration += 1
        refreshTask?.cancel()
        refreshTask = nil
        current = .free
        isLoading = false
        lastErrorMessage = nil
        lastFetchedAt = nil
    }

    private var shouldRefresh: Bool {
        guard let lastFetchedAt else {
            return true
        }
        return now().timeIntervalSince(lastFetchedAt) >= refreshInterval
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

func resolveEntitlementsErrorMessage(_ error: Error) -> String {
    let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    return message.isEmpty ? "Unable to load entitlements." : message
}
