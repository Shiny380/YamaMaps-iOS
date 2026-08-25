import Foundation
import CoreGraphics

let buyMeACoffeeURLString = "https://buymeacoffee.com/dmcdev"
let settingsBottomActionButtonHeight: CGFloat = 40
let settingsDockOptionMinWidth: CGFloat = 84
let feedbackMinimumCharacterCount = 20
let feedbackUserUnavailableMessage = "Unable to submit feedback: user not available."
let feedbackInvalidEmailMessage = "Enter valid email or leave blank."
let feedbackTooShortMessage = "Feedback must be more than 20 characters."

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
