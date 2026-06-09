import Foundation

protocol IntroSeenKeyValueStoring {
    func object(forKey defaultName: String) -> Any?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: IntroSeenKeyValueStoring {}

struct IntroSeenStore {
    private enum Constants {
        static let keyPrefix = "intro_seen_"
    }

    private let storage: any IntroSeenKeyValueStoring

    init(storage: any IntroSeenKeyValueStoring = UserDefaults.standard) {
        self.storage = storage
    }

    func hasSeenIntro(userID: String) -> Bool {
        hasSeenIntro(from: storage.object(forKey: keyName(for: userID)) as? Bool)
    }

    func markIntroSeen(userID: String) {
        storage.set(true, forKey: keyName(for: userID))
    }

    func resetIntroSeen(userID: String) {
        storage.removeObject(forKey: keyName(for: userID))
    }

    func keyName(for userID: String) -> String {
        Constants.keyPrefix + userID
    }

    func hasSeenIntro(from storedValue: Bool?) -> Bool {
        storedValue == true
    }
}
