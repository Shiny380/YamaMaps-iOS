import Foundation

struct SessionTokens: Equatable, Codable, Sendable {
    let accessToken: String
    let refreshToken: String?

    init(accessToken: String, refreshToken: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}
