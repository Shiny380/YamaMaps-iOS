import Foundation

enum CanvasDocumentIOError: Error, Equatable {
    case unableToOpenSelectedFile
    case unableToOpenExportDestination
}

enum CanvasDocumentIO {
    static func resolveDisplayName(sourceURL: URL) -> String? {
        if let values = try? sourceURL.resourceValues(forKeys: [.nameKey]),
           let name = values.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        let fallback = sourceURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? nil : fallback
    }

    static func readText(from sourceURL: URL) throws -> String {
        let startedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if startedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        guard let data = try? Data(contentsOf: sourceURL),
              let text = String(data: data, encoding: .utf8) else {
            throw CanvasDocumentIOError.unableToOpenSelectedFile
        }
        return text
    }

    static func writeText(_ text: String, to destinationURL: URL) throws {
        let startedAccess = destinationURL.startAccessingSecurityScopedResource()
        defer {
            if startedAccess {
                destinationURL.stopAccessingSecurityScopedResource()
            }
        }

        let parentURL = destinationURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentURL, withIntermediateDirectories: true)
        guard let data = text.data(using: .utf8) else {
            throw CanvasDocumentIOError.unableToOpenExportDestination
        }

        do {
            try data.write(to: destinationURL, options: .atomic)
        } catch {
            throw CanvasDocumentIOError.unableToOpenExportDestination
        }
    }
}
