import Foundation
import Testing
@testable import yama

@MainActor
struct ServerConnectionMonitorTests {

    @Test func tracksMatchesConfiguredServerSchemeHostAndPort() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "http://127.0.0.1:8080")

        #expect(monitor.tracks(url: URL(string: "http://127.0.0.1:8080/api/tiles/styles.json")!))
        #expect(!monitor.tracks(url: URL(string: "https://127.0.0.1:8080/api/tiles/styles.json")!))
        #expect(!monitor.tracks(url: URL(string: "http://example.com:8080/api/tiles/styles.json")!))
    }

    @Test func reportConnectionFailureAndSuccessUpdatesIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "http://127.0.0.1:8080")

        monitor.reportConnectionFailure()
        #expect(monitor.hasConnectionIssue)

        monitor.reportConnectionSuccess()
        #expect(!monitor.hasConnectionIssue)
    }

    @Test func updateTrackedServerBaseURLSwitchesHostAndClearsIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "http://127.0.0.1:8080")

        monitor.reportConnectionFailure()
        monitor.updateTrackedServerBaseURL("https://maps.example.com")

        #expect(!monitor.hasConnectionIssue)
        #expect(!monitor.tracks(url: URL(string: "http://127.0.0.1:8080/api/tiles/styles.json")!))
        #expect(monitor.tracks(url: URL(string: "https://maps.example.com/api/tiles/styles.json")!))
    }

    @Test func trackedRequestSuccessClearsIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://maps.example.com")
        let trackedURL = URL(string: "https://maps.example.com/v1/available_regions")!

        monitor.reportConnectionFailure()
        monitor.reportTrackedRequestSuccess(for: trackedURL)

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func trackedNonCancelledFailureSetsIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://maps.example.com")
        let trackedURL = URL(string: "https://maps.example.com/v1/available_regions")!

        monitor.reportTrackedRequestFailure(for: trackedURL, error: URLError(.notConnectedToInternet))

        #expect(monitor.hasConnectionIssue)
    }

    @Test func trackedCancelledFailureDoesNotSetIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://maps.example.com")
        let trackedURL = URL(string: "https://maps.example.com/v1/available_regions")!

        monitor.reportTrackedRequestFailure(for: trackedURL, error: URLError(.cancelled))

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func untrackedFailureDoesNotSetIssueState() {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://maps.example.com")
        let untrackedURL = URL(string: "https://other.example.com/v1/available_regions")!

        monitor.reportTrackedRequestFailure(for: untrackedURL, error: URLError(.timedOut))

        #expect(!monitor.hasConnectionIssue)
    }
}
