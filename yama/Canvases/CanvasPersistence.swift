import CryptoKit
import Foundation

struct SavedCanvas: Equatable, Sendable, Codable {
    let id: String
    let userID: String
    let regionID: String
    let info: CanvasInfo
    let createdAtEpochMilliseconds: Int64
    let updatedAtEpochMilliseconds: Int64
    let drawings: [MapDrawing]

    var name: String {
        info.title ?? ""
    }

    var notes: String {
        info.notes
    }
}

private struct StoredCanvasRecord: Codable {
    let id: String
    let userID: String
    let regionID: String
    let name: String?
    let notes: String?
    let info: CanvasInfo?
    let createdAtEpochMilliseconds: Int64
    let updatedAtEpochMilliseconds: Int64
    let drawings: [MapDrawing]

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "userId"
        case regionID = "regionId"
        case name
        case notes
        case info
        case createdAtEpochMilliseconds = "createdAtEpochMs"
        case updatedAtEpochMilliseconds = "updatedAtEpochMs"
        case drawings
    }

    func toSavedCanvas() -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: userID,
            regionID: regionID,
            info: info ?? CanvasInfo(title: name, notes: notes ?? ""),
            createdAtEpochMilliseconds: createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: updatedAtEpochMilliseconds,
            drawings: drawings
        )
    }
}

func encodeSavedCanvases(_ canvases: [SavedCanvas], encoder: JSONEncoder = canvasJSONEncoder()) throws -> String {
    let records = canvases.map { canvas in
        StoredCanvasRecord(
            id: canvas.id,
            userID: canvas.userID,
            regionID: canvas.regionID,
            name: nil,
            notes: nil,
            info: canvas.info,
            createdAtEpochMilliseconds: canvas.createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: canvas.updatedAtEpochMilliseconds,
            drawings: canvas.drawings
        )
    }
    let data = try encoder.encode(records)
    guard let json = String(data: data, encoding: .utf8) else {
        throw CocoaError(.fileWriteInapplicableStringEncoding)
    }
    return json
}

func decodeSavedCanvases(_ rawJSON: String, decoder: JSONDecoder = canvasJSONDecoder()) throws -> [SavedCanvas] {
    let records = try decoder.decode([StoredCanvasRecord].self, from: Data(rawJSON.utf8))
    return records.map { $0.toSavedCanvas() }
}

func loadAllSavedCanvasesFromEntries(
    _ entries: [String: String],
    userID: String,
    decoder: JSONDecoder = canvasJSONDecoder()
) -> [SavedCanvas] {
    let canvases = entries.compactMap { key, rawJSON -> [SavedCanvas]? in
        guard key.hasPrefix(CanvasRepository.filePrefix) else {
            return nil
        }
        return try? decodeSavedCanvases(rawJSON, decoder: decoder)
    }
    .flatMap { $0 }
    .filter { $0.userID == userID }

    return Dictionary(grouping: canvases, by: \.id)
        .values
        .compactMap { $0.max(by: { $0.updatedAtEpochMilliseconds < $1.updatedAtEpochMilliseconds }) }
        .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
}

func canvasJSONEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
}

func canvasJSONDecoder() -> JSONDecoder {
    JSONDecoder()
}

struct CanvasRepository {
    static let directoryName = "saved-canvases-v3"
    static let filePrefix = "saved_canvas_"

    private let fileManager: FileManager
    private let rootDirectoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        rootDirectoryURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        fileManager: FileManager = .default,
        encoder: JSONEncoder = canvasJSONEncoder(),
        decoder: JSONDecoder = canvasJSONDecoder()
    ) {
        self.rootDirectoryURL = rootDirectoryURL
        self.fileManager = fileManager
        self.encoder = encoder
        self.decoder = decoder
    }

    func loadCanvases(userID: String, regionID: String) throws -> [SavedCanvas] {
        let fileURL = fileURLForUserRegion(userID: userID, regionID: regionID)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }
        let rawJSON = try String(contentsOf: fileURL, encoding: .utf8)
        return try decodeSavedCanvases(rawJSON, decoder: decoder)
            .filter { $0.userID == userID && $0.regionID == regionID }
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    func loadAllCanvases(userID: String) throws -> [SavedCanvas] {
        let directoryURL = canvasesDirectoryURL()
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return []
        }

        let fileURLs = try fileManager.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(Self.filePrefix) && $0.pathExtension == "json" }

        let keyValuePairs: [(String, String)] = fileURLs.compactMap { fileURL in
            guard let rawJSON = try? String(contentsOf: fileURL, encoding: .utf8) else {
                return nil
            }
            return (fileURL.lastPathComponent, rawJSON)
        }
        let entries = Dictionary(uniqueKeysWithValues: keyValuePairs)
        return loadAllSavedCanvasesFromEntries(entries, userID: userID, decoder: decoder)
    }

    func saveCanvas(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String = "",
        drawings: [MapDrawing],
        now: Int64 = Int64(Date().timeIntervalSince1970 * 1_000)
    ) throws -> SavedCanvas {
        var currentCanvases = try loadCanvases(userID: userID, regionID: regionID)
        let existingIndex = canvasID.flatMap { id in currentCanvases.firstIndex(where: { $0.id == id }) }

        let savedCanvas: SavedCanvas
        if let existingIndex {
            let existing = currentCanvases[existingIndex]
            savedCanvas = SavedCanvas(
                id: existing.id,
                userID: existing.userID,
                regionID: existing.regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: existing.createdAtEpochMilliseconds,
                updatedAtEpochMilliseconds: now,
                drawings: drawings
            )
            currentCanvases[existingIndex] = savedCanvas
        } else {
            savedCanvas = SavedCanvas(
                id: UUID().uuidString,
                userID: userID,
                regionID: regionID,
                info: CanvasInfo(title: name, notes: notes),
                createdAtEpochMilliseconds: now,
                updatedAtEpochMilliseconds: now,
                drawings: drawings
            )
            currentCanvases.append(savedCanvas)
        }

        try writeCanvases(currentCanvases, userID: userID, regionID: regionID)
        return savedCanvas
    }

    func deleteCanvas(userID: String, regionID: String, canvasID: String) throws {
        let remaining = try loadCanvases(userID: userID, regionID: regionID)
            .filter { $0.id != canvasID }
        try writeCanvases(remaining, userID: userID, regionID: regionID)
    }

    private func writeCanvases(_ canvases: [SavedCanvas], userID: String, regionID: String) throws {
        let fileURL = fileURLForUserRegion(userID: userID, regionID: regionID)
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let json = try encodeSavedCanvases(
            canvases.sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds },
            encoder: encoder
        )
        try json.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    private func canvasesDirectoryURL() -> URL {
        rootDirectoryURL.appendingPathComponent(Self.directoryName, isDirectory: true)
    }

    private func fileURLForUserRegion(userID: String, regionID: String) -> URL {
        canvasesDirectoryURL().appendingPathComponent(
            "\(Self.filePrefix)\(stableKeyPart(userID))_\(stableKeyPart(regionID)).json",
            isDirectory: false
        )
    }

    private func stableKeyPart(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
