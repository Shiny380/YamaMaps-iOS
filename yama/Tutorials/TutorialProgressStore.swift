import Foundation

protocol TutorialKeyValueStoring {
    func object(forKey defaultName: String) -> Any?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: TutorialKeyValueStoring {}

struct TutorialProgressStore {
    private enum Constants {
        static let keyPrefix = "tutorial_completed_"
    }

    private let storage: any TutorialKeyValueStoring

    init(storage: any TutorialKeyValueStoring = UserDefaults.standard) {
        self.storage = storage
    }

    func hasCompleted(_ tutorialID: TutorialID, userID: String) -> Bool {
        storage.object(forKey: keyName(for: tutorialID, userID: userID)) as? Bool == true
    }

    func markCompleted(_ tutorialID: TutorialID, userID: String) {
        storage.set(true, forKey: keyName(for: tutorialID, userID: userID))
    }

    func reset(_ tutorialID: TutorialID, userID: String) {
        storage.removeObject(forKey: keyName(for: tutorialID, userID: userID))
    }

    func keyName(for tutorialID: TutorialID, userID: String) -> String {
        "\(Constants.keyPrefix)\(tutorialID.rawValue)_\(userID)"
    }

}
