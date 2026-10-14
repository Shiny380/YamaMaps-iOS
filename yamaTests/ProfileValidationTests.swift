import Testing
@testable import yama

struct ProfileValidationTests {
    @Test func usernameNormalizationLowercasesFiltersAndCapsLength() {
        let normalized = normalizeProfileUsernameInput(
            "DaN-_ " + String(repeating: "A", count: 40)
        )

        #expect(normalized.hasPrefix("dan_"))
        #expect(normalized.count == profileUsernameMaxLength)
        #expect(normalized.allSatisfy {
            $0 == "_" || ("a"..."z").contains($0) || ("0"..."9").contains($0)
        })
    }

    @Test func validBoundaryValuesPassValidation() {
        let errors = validateProfileDraft(
            ProfileDraft(
                username: "abc",
                displayName: String(repeating: "d", count: profileDisplayNameMaxLength),
                bio: String(repeating: "b", count: profileBioMaxLength),
                websiteURL: String(repeating: "w", count: profileWebsiteMaxLength)
            )
        )

        #expect(errors.isValid)
    }

    @Test func invalidLengthsAreRejected() {
        let errors = validateProfileDraft(
            ProfileDraft(
                username: "ab",
                displayName: String(repeating: "d", count: profileDisplayNameMaxLength + 1),
                bio: String(repeating: "b", count: profileBioMaxLength + 1),
                websiteURL: String(repeating: "w", count: profileWebsiteMaxLength + 1)
            )
        )

        #expect(!errors.isValid)
        #expect(errors.username != nil)
        #expect(errors.displayName != nil)
        #expect(errors.bio != nil)
        #expect(errors.websiteURL != nil)
    }

    @Test func unicodeScalarCountMatchesServerStyleLength() {
        #expect(profileCharacterCount("a😀") == 2)
    }

    @Test func externalURLAddsHttpsWhenSchemeIsMissing() {
        #expect(profileExternalURL("example.com")?.absoluteString == "https://example.com")
        #expect(profileExternalURL("javascript:alert(1)") == nil)
    }

    @Test func initialsUseFirstTwoWords() {
        #expect(profileInitials("Daniel McKinnell") == "DM")
        #expect(profileInitials("  ") == "Y")
    }
}
