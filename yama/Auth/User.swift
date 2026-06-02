import Foundation

struct User: Equatable, Codable, Sendable {
    let id: String
    let displayName: String?
    let email: String?
}
