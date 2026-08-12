import Foundation
import Observation

@MainActor
@Observable
final class EntitlementsStore {
    private let repository: EntitlementsRepository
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
        refreshInterval: TimeInterval = 300,
        now: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.refreshInterval = refreshInterval
        self.now = now
    }

    convenience init(
        refreshInterval: TimeInterval = 300,
        now: @escaping () -> Date = Date.init
    ) {
        self.init(
            repository: EntitlementsRepository(
                client: SharedAuthenticatedHTTPClient(
                    authRepository: SupabaseAuthRepository(unauthorizedNotifier: UnauthorizedNotifier())
                )
            ),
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
                self.lastFetchedAt = self.now()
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

func resolveEntitlementsErrorMessage(_ error: Error) -> String {
    let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    return message.isEmpty ? "Unable to load entitlements." : message
}
