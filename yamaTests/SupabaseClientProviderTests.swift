import Foundation
import Testing
@testable import yama

struct SupabaseClientProviderTests {

    @Test func returnsNilWhenPublishableKeyIsBlank() throws {
        let provider = SupabaseClientProvider(
            configProvider: StubSupabaseConfigProvider(supabasePublishableKey: "   "),
            runtimeServerEnvironment: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore())
        )

        #expect(provider.isConfigured() == false)
        let configuration = try provider.currentConfiguration()
        if case .some = configuration {
            Issue.record("Expected no Supabase configuration when the publishable key is blank")
        }
        #expect(try provider.clientOrNil() == nil)
        #expect(provider.configuredBaseURLString == nil)
        #expect(provider.configuredPublishableKey == nil)
        #expect(throws: SupabaseClientProviderError.blankPublishableKey) {
            _ = try provider.requireClient()
        }
    }

    @Test func buildsConfigurationFromRuntimeServerURLAndTrimmedPublishableKey() throws {
        let runtimeEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: " https://example.com/base/ "),
            allowsRuntimeOverride: true
        )
        let provider = SupabaseClientProvider(
            configProvider: StubSupabaseConfigProvider(supabasePublishableKey: " key-123 \n"),
            runtimeServerEnvironment: runtimeEnvironment,
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore())
        )

        let configuration = try #require(try provider.currentConfiguration())

        #expect(provider.isConfigured())
        #expect(configuration.baseURLString == "https://example.com/base")
        #expect(configuration.supabaseURL.absoluteString == "https://example.com/base")
        #expect(configuration.publishableKey == "key-123")
    }

    @Test func reusesClientForSameConfigurationAndRebuildsAfterRuntimeOverrideChange() throws {
        let runtimeEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
        let provider = SupabaseClientProvider(
            configProvider: StubSupabaseConfigProvider(supabasePublishableKey: "publishable-key"),
            runtimeServerEnvironment: runtimeEnvironment,
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore())
        )

        let firstClient = try #require(try provider.clientOrNil())
        let secondClient = try #require(try provider.clientOrNil())

        #expect(ObjectIdentifier(firstClient) == ObjectIdentifier(secondClient))
        #expect(provider.configuredBaseURLString == "https://example.com")
        #expect(provider.configuredPublishableKey == "publishable-key")

        try runtimeEnvironment.applyDebugOverride("https://debug.example.com/")
        let rebuiltClient = try #require(try provider.clientOrNil())

        #expect(ObjectIdentifier(firstClient) != ObjectIdentifier(rebuiltClient))
        #expect(provider.configuredBaseURLString == "https://debug.example.com")
        #expect(provider.configuredPublishableKey == "publishable-key")

        provider.reset()
        #expect(provider.configuredBaseURLString == nil)
        #expect(provider.configuredPublishableKey == nil)
    }

    @Test func propagatesInvalidServerConfigurationErrors() {
        let provider = SupabaseClientProvider(
            configProvider: StubSupabaseConfigProvider(supabasePublishableKey: "publishable-key"),
            runtimeServerEnvironment: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com?bad=1"),
                allowsRuntimeOverride: true
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore())
        )

        #expect(throws: SupabaseClientProviderError.invalidServerURL) {
            _ = try provider.currentConfiguration()
        }
    }
}
