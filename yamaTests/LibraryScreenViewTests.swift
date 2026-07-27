import Testing
@testable import yama

struct LibraryScreenViewTests {
    @Test func resolveLibraryTabDefaultsToActivities() {
        #expect(resolveLibraryTab(savedKey: nil) == "activities")
        #expect(resolveLibraryTab(savedKey: "") == "activities")
        #expect(resolveLibraryTab(savedKey: "unknown") == "activities")
    }

    @Test func resolveLibraryTabKeepsSupportedValues() {
        #expect(resolveLibraryTab(savedKey: "activities") == "activities")
        #expect(resolveLibraryTab(savedKey: "plans") == "plans")
    }

    @Test func libraryItemDisplayTitleFallsBackForBlankValues() {
        #expect(libraryItemDisplayTitle(nil) == "No title")
        #expect(libraryItemDisplayTitle("  ") == "No title")
        #expect(libraryItemDisplayTitle(" Summit loop ") == "Summit loop")
    }

    @Test func libraryPublishVisibilityDescriptionsMatchAndroidStyleOptions() {
        let options = libraryPublishVisibilityOptions()

        #expect(options.map(\.visibility) == [.public, .unlisted])
        #expect(options.map(\.title) == ["Public", "Unlisted"])
        #expect(libraryPublishVisibilityTitle(.public) == "Public")
        #expect(libraryPublishVisibilityTitle(.unlisted) == "Unlisted")
        #expect(libraryPublishVisibilityDescription(.public) == "Visible in community lists and map discovery.")
        #expect(libraryPublishVisibilityDescription(.unlisted) == "Hidden from public lists. Only people with link can open it.")
    }
}
