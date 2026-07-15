import Foundation
import Testing
@testable import yama

@MainActor
struct AuthModelTests {

    @Test func userPreservesAndroidParityFields() {
        let user = User(id: "user-123", displayName: "Taylor", email: "taylor@example.com")

        #expect(user.id == "user-123")
        #expect(user.displayName == "Taylor")
        #expect(user.email == "taylor@example.com")
    }

    @Test func userSupportsOptionalDisplayNameAndEmail() {
        let user = User(id: "debug-user", displayName: nil, email: nil)

        #expect(user.id == "debug-user")
        #expect(user.displayName == nil)
        #expect(user.email == nil)
    }

    @Test func userRoundTripsThroughCodable() throws {
        let user = User(id: "user-456", displayName: nil, email: "person@example.com")
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let encodedUser = try encoder.encode(user)
        let decodedUser = try decoder.decode(User.self, from: encodedUser)

        #expect(decodedUser == user)
    }
}
