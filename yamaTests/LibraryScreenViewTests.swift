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
}
