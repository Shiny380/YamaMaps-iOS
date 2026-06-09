import Foundation

enum FeedbackAPIError: Error, Equatable {
    case invalidResponse(statusCode: Int, message: String)
}

extension FeedbackAPIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidResponse(let statusCode, let message):
            let suffix = message.isEmpty ? "" : ": \(message)"
            return "Feedback submit failed with code \(statusCode)\(suffix)"
        }
    }
}

struct FeedbackAPI {
    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder

    init(
        client: SharedAuthenticatedHTTPClient,
        endpoints: ServerEndpointBuilder = ServerEndpointBuilder()
    ) {
        self.client = client
        self.endpoints = endpoints
    }

    func submitFeedback(
        userID: String,
        name: String?,
        email: String?,
        feedback: String
    ) async throws {
        let payload: [String: Any?] = [
            "userId": userID,
            "name": name,
            "email": email,
            "feedback": feedback
        ]
        let body = try JSONSerialization.data(withJSONObject: payload.mapValues { $0 ?? NSNull() })
        let response = try await client.send(
            HTTPRequest(
                url: try endpoints.feedbackSubmitURL(),
                method: .post,
                headers: ["Content-Type": "application/json; charset=utf-8"],
                body: body
            )
        )

        guard (200..<300).contains(response.statusCode) else {
            let message = String(data: response.body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw FeedbackAPIError.invalidResponse(statusCode: response.statusCode, message: message)
        }
    }
}
