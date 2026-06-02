import Foundation

protocol KeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: KeyValueStoring {
    func set(_ value: String?, forKey key: String) {
        self.setValue(value, forKey: key)
    }
}

struct CachedUserStore {
    private enum Keys {
        static let user = "user"
    }

    private let storage: any KeyValueStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var currentUser: User?

    init(
        storage: any KeyValueStoring = UserDefaults.standard,
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder(),
        currentUser: User? = nil
    ) {
        self.storage = storage
        self.encoder = encoder
        self.decoder = decoder
        self.currentUser = currentUser
    }

    mutating func saveUser(_ user: User) throws {
        let data = try encoder.encode(user)
        guard let json = String(data: data, encoding: .utf8) else {
            throw CachedUserStoreError.invalidEncodedUser
        }
        currentUser = user
        storage.set(json, forKey: Keys.user)
    }

    mutating func loadUser() throws -> User? {
        if let currentUser {
            return currentUser
        }

        guard let json = storage.string(forKey: Keys.user) else {
            return nil
        }
        guard let data = json.data(using: .utf8) else {
            throw CachedUserStoreError.invalidStoredUser
        }

        let user = try decoder.decode(User.self, from: data)
        currentUser = user
        return user
    }

    mutating func clear() {
        currentUser = nil
        storage.removeObject(forKey: Keys.user)
    }
}

enum CachedUserStoreError: Error, Equatable {
    case invalidEncodedUser
    case invalidStoredUser
}
