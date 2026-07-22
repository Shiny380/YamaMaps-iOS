import Foundation
import CoreGraphics

let buyMeACoffeeURLString = "https://buymeacoffee.com/dmcdev"
let websiteRoadmapURLString = "yamamaps.com/#roadmap"
let settingsBottomActionButtonHeight: CGFloat = 40
let settingsDockOptionMinWidth: CGFloat = 84
let feedbackMinimumCharacterCount = 20
let feedbackUserUnavailableMessage = "Unable to submit feedback: user not available."
let feedbackInvalidEmailMessage = "Enter valid email or leave blank."
let feedbackTooShortMessage = "Feedback must be more than 20 characters."

struct IntroductionPageContent: Equatable, Sendable {
    let title: String
    let description: String
    let bullets: [String]
    let footerLinkPrefixText: String?
    let footerLinkText: String?
    let footerLinkURLString: String?

    init(
        title: String,
        description: String,
        bullets: [String],
        footerLinkPrefixText: String? = nil,
        footerLinkText: String? = nil,
        footerLinkURLString: String? = nil
    ) {
        self.title = title
        self.description = description
        self.bullets = bullets
        self.footerLinkPrefixText = footerLinkPrefixText
        self.footerLinkText = footerLinkText
        self.footerLinkURLString = footerLinkURLString
    }
}

let introductionPages: [IntroductionPageContent] = [
    IntroductionPageContent(
        title: "Welcome to Yama Maps! 山",
        description: "A quick intro before you explore.",
        bullets: [
            "This is not just another MapBox app with a different skin",
            "Better planning and tracking tools",
            "Higher detail, custom curated maps",
            "Community info"
        ]
    ),
    IntroductionPageContent(
        title: "Regions and Maps",
        description: "Browse available custom curated region maps.\n\nOr simply explore the world.",
        bullets: [
            "Best available elevation data",
            "See your area in the highest available detail",
            "All the visual layers you need for your trips",
            "Local styles available",
            "Download for offline"
        ]
    ),
    IntroductionPageContent(
        title: "Bearing Box",
        description: "The info box up the top of the map",
        bullets: [
            "Tap to expand and collapse",
            "Tap coordinates to copy them",
            "Your location info",
            "Crosshair location info",
            "Bearing"
        ]
    ),
    IntroductionPageContent(
        title: "Record",
        description: "Standard record a route tools with stats",
        bullets: [
            "Import/Export",
            "Elevation graph",
            "Live stats"
        ]
    ),
    IntroductionPageContent(
        title: "Plan",
        description: "Enter planning mode and scribble the map to your hearts content",
        bullets: [
            "POIs",
            "Line tool: Straight + Freehand + Live track",
            "Shape tools: Polygon, Rectangle, Ellipse",
            "Eraser",
            "Color code everything",
            "Tap on drawings again to edit them",
            "Notes, notes, notes"
        ]
    ),
    IntroductionPageContent(
        title: "Plan  |  Line tool",
        description: "How to use my favourite tool",
        bullets: [
            "Place points by tapping the map",
            "Enter freehand mode by holding the first tap or last point before dragging",
            "Move points by dragging them",
            "Continue/edit an existing line by selecting the line and holding either of the end points",
            "See the elevation graph"
        ]
    ),
    IntroductionPageContent(
        title: "Plan  |  Line tool",
        description: "Track your distance along a line",
        bullets: [
            "Select a line and click track",
            "Top bearing box will show your distance to both start + end points"
        ]
    ),
    IntroductionPageContent(
        title: "Now go explore!",
        description: "Feel free to send me feedback in the settings page.\n\nThis goes directly to my personal email so spark up a discussion!",
        bullets: [
            "Criticism, feature requests, new region request, new idea, bugs, all of it"
        ],
        footerLinkPrefixText: "Check out the roadmap if you like where this is going: ",
        footerLinkText: websiteRoadmapURLString,
        footerLinkURLString: websiteRoadmapURLString
    )
]

func isLastIntroductionPage(currentPage: Int, pageCount: Int) -> Bool {
    pageCount > 0 && currentPage == pageCount - 1
}

func resolveIntroductionPrimaryButtonLabel(currentPage: Int, pageCount: Int) -> String {
    isLastIntroductionPage(currentPage: currentPage, pageCount: pageCount) ? "Done" : "Next"
}

func shouldRenderIntroductionDialog(
    showIntroductionDialog: Bool,
    hasExternalConfirm: Bool,
    hasCanvasCloseDialog: Bool,
    hasCanvasSaveDialog: Bool
) -> Bool {
    showIntroductionDialog && !hasExternalConfirm && !hasCanvasCloseDialog && !hasCanvasSaveDialog
}

func resolveExternalURLString(_ value: String) -> String {
    if value.hasPrefix("http://") || value.hasPrefix("https://") {
        return value
    }
    return "https://\(value)"
}

func feedbackValidationMessage(
    isUserAvailable: Bool,
    email: String,
    feedback: String
) -> String? {
    let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedFeedback = feedback.trimmingCharacters(in: .whitespacesAndNewlines)

    if !isUserAvailable {
        return feedbackUserUnavailableMessage
    }
    if !trimmedEmail.isEmpty && !LoginFlowController.isValidEmail(trimmedEmail) {
        return feedbackInvalidEmailMessage
    }
    if trimmedFeedback.count <= feedbackMinimumCharacterCount {
        return feedbackTooShortMessage
    }
    return nil
}

func hostSelectionRange(_ url: String) -> NSRange? {
    let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedURL.isEmpty else {
        return nil
    }

    let schemeRegex = try? NSRegularExpression(pattern: "^[A-Za-z][A-Za-z0-9+.-]*://")
    let fullRange = NSRange(location: 0, length: (trimmedURL as NSString).length)
    let schemeMatch = schemeRegex?.firstMatch(in: trimmedURL, range: fullRange)
    let hostStart = schemeMatch.map { $0.range.location + $0.range.length } ?? 0
    guard hostStart < (trimmedURL as NSString).length else {
        return nil
    }

    let hostEnd: Int
    if (trimmedURL as NSString).substring(with: NSRange(location: hostStart, length: 1)) == "[" {
        let closingBracket = (trimmedURL as NSString).range(of: "]", options: [], range: NSRange(location: hostStart + 1, length: (trimmedURL as NSString).length - hostStart - 1))
        hostEnd = closingBracket.location == NSNotFound ? (trimmedURL as NSString).length : closingBracket.location + 1
    } else {
        let delimiters = CharacterSet(charactersIn: ":/?#")
        var foundIndex: Int?
        for index in hostStart..<(trimmedURL as NSString).length {
            let scalar = (trimmedURL as NSString).substring(with: NSRange(location: index, length: 1)).unicodeScalars.first
            if let scalar, delimiters.contains(scalar) {
                foundIndex = index
                break
            }
        }
        hostEnd = foundIndex ?? (trimmedURL as NSString).length
    }

    guard hostEnd > hostStart else {
        return nil
    }
    return NSRange(location: hostStart, length: hostEnd - hostStart)
}
