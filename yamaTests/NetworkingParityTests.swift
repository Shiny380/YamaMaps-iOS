import Foundation
import Testing
@testable import yama

@MainActor
struct NetworkingParityTests {

    @Test func serverEnvironmentRejectsBlankBaseURL() {
        #expect(throws: ServerEnvironmentError.blankServerURL) {
            _ = try ServerEnvironment(serverURL: "   ")
        }
    }

    @Test func serverEnvironmentPreservesValidBaseURLPathWhileNormalizingTrailingSlash() throws {
        let environment = try ServerEnvironment(serverURL: " https://example.com/api/maps/ ")

        #expect(environment.normalizedBaseURLString == "https://example.com/api/maps")
    }

    @Test func serverEnvironmentRejectsQueryAndFragment() {
        #expect(throws: ServerEnvironmentError.invalidServerURL) {
            _ = try ServerEnvironment(serverURL: "https://example.com?foo=bar")
        }
        #expect(throws: ServerEnvironmentError.invalidServerURL) {
            _ = try ServerEnvironment(serverURL: "https://example.com#frag")
        }
    }

    @Test func runtimeServerEnvironmentUsesBundledURLWhenNoOverrideSet() throws {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: " https://example.com/ "),
            allowsRuntimeOverride: true
        )

        #expect(try environment.currentServerBaseURLString() == "https://example.com")
        #expect(try environment.currentServerEnvironment().onlineURL().absoluteString == "https://example.com/v0")
    }

    @Test func runtimeServerEnvironmentUsesNormalizedOverrideUntilReset() throws {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )

        try environment.applyDebugOverride(" http://10.0.2.2:9000/ ")
        #expect(try environment.currentServerBaseURLString() == "http://10.0.2.2:9000")
        #expect(environment.debugOverrideBaseURLString == "http://10.0.2.2:9000")

        environment.resetDebugOverride()
        #expect(try environment.currentServerBaseURLString() == "https://example.com")
        #expect(environment.debugOverrideBaseURLString == nil)
    }

    @Test func runtimeServerEnvironmentRejectsQueryAndFragmentInBaseURL() {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )

        #expect(environment.isValidServerBaseURL("http://example.com:8080/"))
        #expect(!environment.isValidServerBaseURL("http://example.com?foo=bar"))
        #expect(!environment.isValidServerBaseURL("http://example.com#frag"))
    }

    @Test func endpointBuilderBuildsExpectedParityURLs() throws {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
        let endpoints = ServerEndpointBuilder(environmentProvider: environment)

        #expect(try endpoints.availableRegionsURL().absoluteString == "https://example.com/v0/available_regions")
        #expect(try endpoints.baseStylesURL(id: "ignored").absoluteString == "https://example.com/v0/tiles/styles.json")
        #expect(try endpoints.styleURL(id: "satellite").absoluteString == "https://example.com/v0/tiles/styles/satellite/style.json")
        #expect(try endpoints.feedbackSubmitURL().absoluteString == "https://example.com/v0/be/feedback/submit")
        #expect(try endpoints.authSessionRefreshURL().absoluteString == "https://example.com/v0/auth/session/refresh")
    }

    @Test func endpointBuilderBuildsFilteredStyleURLWithRepeatedOrderedSourceParams() throws {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
        let endpoints = ServerEndpointBuilder(environmentProvider: environment)

        #expect(try endpoints.filteredStyleURL(styleID: "satellite", selectedSourceIDs: []).absoluteString == "https://example.com/v0/be/filteredstyle/satellite")
        #expect(try endpoints.filteredStyleURL(styleID: "satellite", selectedSourceIDs: ["roads", "contours"]).absoluteString == "https://example.com/v0/be/filteredstyle/satellite?source=roads&source=contours")
        #expect(try endpoints.filteredStyleURL(styleID: "satellite", selectedSourceIDs: ["roads & tracks", "contours/10m"]).absoluteString == "https://example.com/v0/be/filteredstyle/satellite?source=roads+%26+tracks&source=contours%2F10m")
    }

    @Test func endpointBuilderExtractsStyleIDOnlyFromStandardStyleURL() {
        let endpoints = ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        ))

        #expect(endpoints.styleID(from: URL(string: "https://maps.example.com/api/tiles/styles/satellite/style.json")) == "satellite")
        #expect(endpoints.styleID(from: URL(string: "https://maps.example.com/api/filteredstyle/satellite?source=roads")) == nil)
        #expect(endpoints.styleID(from: URL(string: "https://maps.example.com/api/tiles/styles//style.json")) == nil)
    }

    @Test func authServerConfigurationCanUseRuntimeOverrideState() throws {
        let environment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        )
        try environment.applyDebugOverride("https://debug.example.com/")

        let configuration = AuthServerConfiguration(environmentProvider: environment)

        #expect(try configuration.authSignInUpURL().absoluteString == "https://debug.example.com/v0/auth/signinup")
    }
}
