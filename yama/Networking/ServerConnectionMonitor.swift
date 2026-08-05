import Foundation
import Observation

@Observable
final class ServerConnectionMonitor {
    private var trackedServerURL: URL?
    private(set) var hasConnectionIssue = false

    init(serverBaseURL: String) {
        self.trackedServerURL = URL(string: serverBaseURL)
    }

    func updateTrackedServerBaseURL(_ serverBaseURL: String) {
        trackedServerURL = URL(string: serverBaseURL)
        hasConnectionIssue = false
    }

    func reportConnectionFailure() {
        hasConnectionIssue = true
    }

    func reportConnectionSuccess() {
        hasConnectionIssue = false
    }

    func reportTrackedRequestSuccess(for url: URL) {
        guard tracks(url: url) else { return }
        reportConnectionSuccess()
    }

    func reportTrackedRequestFailure(for url: URL, error: Error) {
        guard tracks(url: url) else { return }
        guard !isCancelled(error) else { return }
        reportConnectionFailure()
    }

    func tracks(url: URL) -> Bool {
        guard let trackedServerURL else { return false }
        return url.scheme == trackedServerURL.scheme &&
            url.host == trackedServerURL.host &&
            resolvedPort(for: url) == resolvedPort(for: trackedServerURL)
    }

    private func isCancelled(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code == .cancelled
        }

        return error.localizedDescription == "Canceled"
    }

    private func resolvedPort(for url: URL) -> Int? {
        if let port = url.port {
            return port
        }

        switch url.scheme?.lowercased() {
        case "http":
            return 80
        case "https":
            return 443
        default:
            return nil
        }
    }
}
