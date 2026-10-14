import Foundation

struct ProfileAvatarCacheStore {
    private let fileManager: FileManager
    private let directoryURL: URL

    init(
        fileManager: FileManager = .default,
        directoryURL: URL? = nil
    ) {
        self.fileManager = fileManager
        let baseURL = directoryURL ??
            fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directoryURL = baseURL.appendingPathComponent(
            "ProfileAvatars",
            isDirectory: true
        )
    }

    func load(path: String) -> Data? {
        try? Data(contentsOf: fileURL(for: path))
    }

    func save(_ data: Data, path: String) throws {
        try ensureDirectory()
        try data.write(to: fileURL(for: path), options: .atomic)
    }

    func remove(path: String) throws {
        let url = fileURL(for: path)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    func removeAll(userID: String) throws {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return }
        let prefix = safeFileName("\(userID)/")
        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        )
        for url in urls where url.lastPathComponent.hasPrefix(prefix) {
            try? fileManager.removeItem(at: url)
        }
    }

    private func ensureDirectory() throws {
        try fileManager.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
    }

    private func fileURL(for path: String) -> URL {
        directoryURL.appendingPathComponent(safeFileName(path))
    }

    private func safeFileName(_ value: String) -> String {
        value.map { character in
            character.isLetter || character.isNumber || character == "." || character == "-"
                ? character
                : "_"
        }
        .reduce(into: "") { $0.append($1) }
    }
}
