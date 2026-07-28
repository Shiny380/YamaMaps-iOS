import Foundation
import Supabase

protocol SupabaseConfigProviding {
    var supabasePublishableKey: String? { get }
}

struct BundleSupabaseConfigProvider: SupabaseConfigProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var supabasePublishableKey: String? {
        bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String
    }
}

enum SupabaseClientProviderError: Error, Equatable {
    case blankPublishableKey
    case blankServerURL
    case invalidServerURL
}

struct SupabaseRuntimeConfiguration: Equatable, Sendable {
    let baseURLString: String
    let supabaseURL: URL
    let publishableKey: String
}

final class SupabaseClientProvider: @unchecked Sendable {
    static let shared = SupabaseClientProvider()

    private let configProvider: any SupabaseConfigProviding
    private let runtimeServerEnvironment: RuntimeServerEnvironment
    private let sessionStore: any AuthLocalStorage
    private let lock = NSLock()

    private var cachedClient: SupabaseClient?
    private(set) var configuredBaseURLString: String?
    private(set) var configuredPublishableKey: String?

    init(
        configProvider: any SupabaseConfigProviding = BundleSupabaseConfigProvider(),
        runtimeServerEnvironment: RuntimeServerEnvironment = .shared,
        sessionStore: any AuthLocalStorage = SupabaseSessionStore()
    ) {
        self.configProvider = configProvider
        self.runtimeServerEnvironment = runtimeServerEnvironment
        self.sessionStore = sessionStore
    }

    func isConfigured() -> Bool {
        configProvider.supabasePublishableKey?.trimmedNonEmpty != nil
    }

    func clientOrNil() throws -> SupabaseClient? {
        guard let configuration = try currentConfiguration() else {
            reset()
            return nil
        }

        lock.lock()
        defer { lock.unlock() }

        if let cachedClient,
           configuredBaseURLString == configuration.baseURLString,
           configuredPublishableKey == configuration.publishableKey {
            return cachedClient
        }

        let client = SupabaseClient(
            supabaseURL: configuration.supabaseURL,
            supabaseKey: configuration.publishableKey,
            options: SupabaseClientOptions(
                auth: .init(
                    storage: sessionStore,
                    storageKey: SupabaseAuthRepository.sessionStorageKey,
                    autoRefreshToken: true,
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
        cachedClient = client
        configuredBaseURLString = configuration.baseURLString
        configuredPublishableKey = configuration.publishableKey
        return client
    }

    func requireClient() throws -> SupabaseClient {
        guard let client = try clientOrNil() else {
            throw SupabaseClientProviderError.blankPublishableKey
        }
        return client
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        cachedClient = nil
        configuredBaseURLString = nil
        configuredPublishableKey = nil
    }

    func currentConfiguration() throws -> SupabaseRuntimeConfiguration? {
        guard let publishableKey = configProvider.supabasePublishableKey?.trimmedNonEmpty else {
            return nil
        }

        do {
            let baseURLString = try runtimeServerEnvironment.currentServerBaseURLString()
            guard let supabaseURL = URL(string: baseURLString) else {
                throw SupabaseClientProviderError.invalidServerURL
            }
            return SupabaseRuntimeConfiguration(
                baseURLString: baseURLString,
                supabaseURL: supabaseURL,
                publishableKey: publishableKey
            )
        } catch let error as ServerEnvironmentError {
            switch error {
            case .blankServerURL:
                throw SupabaseClientProviderError.blankServerURL
            case .invalidServerURL:
                throw SupabaseClientProviderError.invalidServerURL
            }
        } catch let error as SupabaseClientProviderError {
            throw error
        } catch {
            throw SupabaseClientProviderError.invalidServerURL
        }
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
