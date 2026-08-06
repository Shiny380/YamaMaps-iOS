import Foundation
import Observation

@MainActor
@Observable
final class EntitlementsStore {
    private let repository: EntitlementsRepository
    private let refreshInterval: TimeInterval
    private let now: () -> Date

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
        guard !isLoading else {
            return false
        }

        isLoading = true
        lastErrorMessage = nil
        defer {
            isLoading = false
        }

        do {
            let next = try await repository.fetchCurrentUserEntitlements()
            let didChange = current != next
            current = next
            lastFetchedAt = now()
            return didChange
        } catch {
            lastErrorMessage = resolveEntitlementsErrorMessage(error)
            return false
        }
    }

    @discardableResult
    func refreshIfNeeded() async -> Bool {
        guard shouldRefresh else {
            return false
        }
        return await refresh()
    }

    func clear() {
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
