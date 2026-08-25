import Foundation
import Testing
@testable import yama

@MainActor
struct SettingsUIHelpersTests {
    @Test func tutorialsHaveExpectedOrderedSteps() {
        let mainMenu = TutorialDefinitions.mainMenuBasics
        #expect(mainMenu.route == .mainMenu)
        #expect(mainMenu.steps.map(\.target) == [
            nil,
            .mainMenuRegionsList,
            .mainMenuRegionsList,
            .mainMenuCommunityTab
        ])
        #expect(mainMenu.steps[1].placement == .topTrailing)
        #expect(mainMenu.steps[2].placement == .bottomTrailing)

        let map = TutorialDefinitions.mapBasics
        #expect(map.route == .map)
        #expect(map.steps.map(\.target) == [
            .mapBearingBox,
            .mapBearingBox,
            .mapActionDockMenuButton,
            .mapActionDockModes,
            .mapActionDockViews
        ])
        #expect(map.steps[0].advancesOnTargetTap)
        #expect(map.steps[2].advancesOnTargetTap)
        #expect(shouldShowTutorialNextButton(for: map.steps[0]) == false)
        #expect(shouldShowTutorialNextButton(for: map.steps[1]))

        let planning = TutorialDefinitions.planningBasics
        #expect(planning.route == .planning)
        #expect(planning.steps.map(\.target) == [
            .drawingPalette,
            .drawingToolRow,
            .drawingLineTool,
            .drawingLineTool,
            .drawingInfoButton,
            .drawingPickerButton,
            .mapCanvas
        ])
        #expect(planning.steps[3].title == "Line Tool Freehand")
        #expect(planning.steps[6].body == "Mark up the map and share with friends or community.")
    }

    @Test func feedbackValidationMatchesAndroidMessages() {
        #expect(feedbackValidationMessage(
            isUserAvailable: false,
            email: "user@example.com",
            feedback: String(repeating: "a", count: 30)
        ) == feedbackUserUnavailableMessage)
        #expect(feedbackValidationMessage(
            isUserAvailable: true,
            email: "bad-email",
            feedback: String(repeating: "a", count: 30)
        ) == feedbackInvalidEmailMessage)
        #expect(feedbackValidationMessage(
            isUserAvailable: true,
            email: "user@example.com",
            feedback: String(repeating: "a", count: feedbackMinimumCharacterCount)
        ) == feedbackTooShortMessage)
        #expect(feedbackValidationMessage(
            isUserAvailable: true,
            email: "user@example.com",
            feedback: String(repeating: "a", count: feedbackMinimumCharacterCount + 1)
        ) == nil)
    }

    @Test func hostSelectionRangePrefersOnlyTheHostPortion() throws {
        let httpsRange = try #require(hostSelectionRange("https://example.com/path"))
        let httpsText = NSString(string: "https://example.com/path").substring(with: httpsRange)
        #expect(httpsText == "example.com")

        let ipv6Range = try #require(hostSelectionRange("https://[2001:db8::1]:9000/path"))
        let ipv6Text = NSString(string: "https://[2001:db8::1]:9000/path").substring(with: ipv6Range)
        #expect(ipv6Text == "[2001:db8::1]")
    }

    @Test func tutorialDefinitionsResolveAllSupportedTutorialIDs() {
        #expect(TutorialID.allCases.map(TutorialDefinitions.definition(for:)) == [
            TutorialDefinitions.mainMenuBasics,
            TutorialDefinitions.mapBasics,
            TutorialDefinitions.planningBasics
        ])
    }

    @Test func activeColorPresetsMatchAndroidOrderAndTitles() {
        #expect(ActiveColorPreset.allCases.map(\.title) == [
            "Default",
            "Sky blue",
            "Forest green",
            "Light green",
            "Dark orange",
            "Red"
        ])
    }

    @Test func settingsParityConstantsMatchAndroidLayoutValues() {
        #expect(settingsBottomActionButtonHeight == 40)
        #expect(settingsDockOptionMinWidth == 84)
        #expect(feedbackMinimumCharacterCount == 20)
    }
}
