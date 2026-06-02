import Foundation

struct OtpChallenge: Equatable, Codable, Sendable {
    let deviceID: String
    let preAuthSessionID: String
    let email: String
}
