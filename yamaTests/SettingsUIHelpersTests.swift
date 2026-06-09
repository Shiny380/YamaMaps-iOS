import Foundation
import Testing
@testable import yama

struct SettingsUIHelpersTests {
    @Test func introductionPrimaryButtonLabelUsesDoneOnLastPage() {
        #expect(resolveIntroductionPrimaryButtonLabel(currentPage: 0, pageCount: 8) == "Next")
        #expect(resolveIntroductionPrimaryButtonLabel(currentPage: 7, pageCount: 8) == "Done")
        #expect(isLastIntroductionPage(currentPage: 7, pageCount: 8))
    }

    @Test func introductionDialogRenderGateHidesBehindHigherPriorityDialogs() {
        #expect(shouldRenderIntroductionDialog(
            showIntroductionDialog: true,
            hasExternalConfirm: false,
            hasCanvasCloseDialog: false,
            hasCanvasSaveDialog: false
        ))
        #expect(shouldRenderIntroductionDialog(
            showIntroductionDialog: true,
            hasExternalConfirm: true,
            hasCanvasCloseDialog: false,
            hasCanvasSaveDialog: false
        ) == false)
        #expect(shouldRenderIntroductionDialog(
            showIntroductionDialog: true,
            hasExternalConfirm: false,
            hasCanvasCloseDialog: true,
            hasCanvasSaveDialog: false
        ) == false)
        #expect(shouldRenderIntroductionDialog(
            showIntroductionDialog: true,
            hasExternalConfirm: false,
            hasCanvasCloseDialog: false,
            hasCanvasSaveDialog: true
        ) == false)
    }

    @Test func feedbackValidationMatchesAndroidMessages() {
        #expect(feedbackValidationMessage(
            userID: nil,
            email: "",
            feedback: String(repeating: "a", count: 60)
        ) == "Unable to submit feedback: user not available.")
        #expect(feedbackValidationMessage(
            userID: "user-1",
            email: "bad-email",
            feedback: String(repeating: "a", count: 60)
        ) == "Enter a valid email or leave it blank.")
        #expect(feedbackValidationMessage(
            userID: "user-1",
            email: "user@example.com",
            feedback: String(repeating: "a", count: 50)
        ) == "Feedback must be more than 50 characters.")
        #expect(feedbackValidationMessage(
            userID: "user-1",
            email: "user@example.com",
            feedback: String(repeating: "a", count: 51)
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

    @Test func introductionPagesMatchExpectedEightPageParity() {
        #expect(introductionPages.count == 8)
        #expect(introductionPages.first?.title == "Welcome to Yama Maps! 山")
        #expect(introductionPages.last?.title == "Now go explore!")
    }
}
