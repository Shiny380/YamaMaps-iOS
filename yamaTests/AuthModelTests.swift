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

    @Test func sessionTokensAllowsMissingRefreshToken() {
        let tokens = SessionTokens(accessToken: "access-only")

        #expect(tokens.accessToken == "access-only")
        #expect(tokens.refreshToken == nil)
    }

    @Test func authModelsRoundTripThroughCodable() throws {
        let user = User(id: "user-456", displayName: nil, email: "person@example.com")
        let tokens = SessionTokens(accessToken: "access-token", refreshToken: "refresh-token")
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let encodedUser = try encoder.encode(user)
        let encodedTokens = try encoder.encode(tokens)

        let decodedUser = try decoder.decode(User.self, from: encodedUser)
        let decodedTokens = try decoder.decode(SessionTokens.self, from: encodedTokens)

        #expect(decodedUser == user)
        #expect(decodedTokens == tokens)
    }
}
