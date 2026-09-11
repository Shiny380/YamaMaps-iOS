import CryptoKit
import Foundation

struct ImportedRecordingPayload: Equatable, Sendable {
    let route: RecordedRoute
    let requestedFileName: String
    let usedFallbackRegionMetadata: Bool
}

struct ImportedRecordingSaveResult: Equatable, Sendable {
    let recording: SavedRouteRecording
    let usedFallbackRegionMetadata: Bool
}

enum RecordingGPXRepositoryError: Error, Equatable {
    case invalidGPXFile
    case emptyActivityTitle
    case noValidTrackPoints
    case noAvailableRegionContainsRoute
    case recordingNotWritableForCurrentUser
}

struct RecordingGPXRepository {
    static let importInferredRegionSource = "import_inferred_online_region"
    static let extensionsNamespace = "https://yama.example/gpx/extensions/v1"

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    private static func routeTitleDateFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "dd-MM-yyyy HH:mm"
        return formatter
    }

    private let fileManager: FileManager
    private let filesDirectoryURL: URL
    private let localMetadataStore: RecordingLocalMetadataStore
    private let activitySyncStore: ActivitySyncStore

    init(
        filesDirectoryURL: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        fileManager: FileManager = .default
    ) {
        self.filesDirectoryURL = filesDirectoryURL
        self.fileManager = fileManager
        self.localMetadataStore = RecordingLocalMetadataStore(filesDirectoryURL: filesDirectoryURL, fileManager: fileManager)
        self.activitySyncStore = ActivitySyncStore(filesDirectoryURL: filesDirectoryURL, fileManager: fileManager)
    }

    func routesDirectoryURL() -> URL {
        let url = filesDirectoryURL.appendingPathComponent("routes", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func listSavedRecordings(userID: String?, regionID: String) -> [SavedRouteRecording] {
        let trimmedRegionID = regionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegionID.isEmpty else {
            return []
        }

        let directories: [URL] = {
            if let userID = userID?.trimmingCharacters(in: .whitespacesAndNewlines), !userID.isEmpty {
                return [routesDirectoryURL(), userRoutesDirectoryURL(userID: userID)]
            }
            return [routesDirectoryURL()]
        }()

        return listRouteFiles(in: directories)
            .map(migrateLegacyRecordingIfNeeded)
            .compactMap { parseSavedRecording(fileURL: $0, userID: userID) }
            .filter { $0.regionMetadata.regionID == trimmedRegionID }
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    func listAllSavedRecordings(forUserID userID: String) -> [SavedRouteRecording] {
        let trimmedUserID = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUserID.isEmpty else {
            return []
        }

        return listRouteFiles(in: [userRoutesDirectoryURL(userID: trimmedUserID)])
            .map(migrateLegacyRecordingIfNeeded)
            .compactMap { parseSavedRecording(fileURL: $0, userID: trimmedUserID) }
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    func buildDefaultRouteTitle(
        exportedAtEpochMilliseconds: Int64,
        regionName: String?,
        timeZone: TimeZone = .current
    ) -> String {
        let timestamp = Self.routeTitleDateFormatter(timeZone: timeZone).string(from: Date(timeIntervalSince1970: TimeInterval(exportedAtEpochMilliseconds) / 1_000))
        let region = regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Region"
        return "\(timestamp) \(region)"
    }

    func resolveRouteTitle(
        requestedTitle: String,
        exportedAtEpochMilliseconds: Int64,
        regionName: String?,
        timeZone: TimeZone = .current
    ) -> String {
        let title = requestedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty
            ? buildDefaultRouteTitle(
                exportedAtEpochMilliseconds: exportedAtEpochMilliseconds,
                regionName: regionName,
                timeZone: timeZone
            )
            : title
    }

    func buildFileName(title: String) -> String {
        sanitizeRouteFileStem(title).nilIfEmpty ?? "recording"
    }

    func sanitizeRouteFileName(_ input: String) -> String {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = sanitizeRouteFileStem((trimmedInput as NSString).deletingPathExtension)
        return "\((stem.nilIfEmpty ?? "route")).gpx"
    }

    @discardableResult
    func saveRoute(
        userID: String,
        route: RecordedRoute,
        requestedFileName: String
    ) throws -> URL {
        let destinationURL = uniqueDestinationURL(userID: userID, requestedFileName: requestedFileName)
        try fileManager.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let document = GPXDocumentModel.savedRoute(route)
        try write(document: document, to: destinationURL)
        return destinationURL
    }

    func deleteSavedRecording(
        userID: String,
        recording: SavedRouteRecording,
        deleteCloudCopy: Bool = true
    ) throws -> Bool {
        try requireRecordingWritableByUser(userID: userID, recording: recording)
        guard fileManager.fileExists(atPath: recording.backingFileURL.path) else {
            return false
        }
        try fileManager.removeItem(at: recording.backingFileURL)
        try localMetadataStore.remove(userID: userID, recordingID: recording.id)
        if deleteCloudCopy {
            try activitySyncStore.markPendingDeletion(userID: userID, recordingID: recording.id)
        } else {
            try activitySyncStore.remove(userID: userID, recordingID: recording.id)
        }
        return true
    }

    func deleteAllSavedRecordings(userID: String) throws {
        let directoryURL = userRoutesDirectoryURL(userID: userID)
        guard fileManager.fileExists(atPath: directoryURL.path) else {
            return
        }
        try fileManager.removeItem(at: directoryURL)
    }

    func updateSavedRecordingInfo(
        userID: String,
        recording: SavedRouteRecording,
        requestedName: String,
        requestedNotes: String
    ) throws -> SavedRouteRecording {
        try requireRecordingWritableByUser(userID: userID, recording: recording)

        let renamedRouteName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !renamedRouteName.isEmpty else {
            throw RecordingGPXRepositoryError.emptyActivityTitle
        }
        let normalizedNotes = requestedNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetURL = recording.backingFileURL
        let parsed = try readDocument(at: recording.backingFileURL)
        let updatedDocument = parsed.rewritingRouteInfo(
            routeName: renamedRouteName,
            routeNotes: normalizedNotes,
            fallbackRegionMetadata: recording.regionMetadata
        )
        try write(document: updatedDocument, to: targetURL)
        try localMetadataStore.save(
            RecordingLocalMetadata(
                recordingID: recording.id,
                name: renamedRouteName,
                savedAtEpochMilliseconds: recording.savedAtEpochMilliseconds,
                regionMetadata: recording.regionMetadata,
                notes: normalizedNotes
            ),
            userID: userID
        )

        let updatedAt = fileTimestamp(for: targetURL) ?? Int64(Date().timeIntervalSince1970 * 1_000)
        return SavedRouteRecording(
            id: recording.id,
            name: renamedRouteName,
            savedAtEpochMilliseconds: recording.savedAtEpochMilliseconds,
            updatedAtEpochMilliseconds: max(updatedAt, recording.savedAtEpochMilliseconds),
            backingFileURL: targetURL,
            regionMetadata: recording.regionMetadata,
            notes: normalizedNotes
        )
    }

    func loadSavedRoute(_ recording: SavedRouteRecording) -> RecordedRoute? {
        do {
            let parsed = try readDocument(at: recording.backingFileURL)
            let points = parsed.flattenedPoints
            return RecordedRoute(
                name: parsed.preferredRouteName ?? recording.name,
                exportedAtEpochMilliseconds: parsed.preferredRouteTimeEpochMilliseconds ?? recording.savedAtEpochMilliseconds,
                recordedDurationMilliseconds: deriveRecordedRouteDurationMilliseconds(points),
                points: points,
                regionMetadata: parsed.recordingRegionMetadata ?? recording.regionMetadata,
                notes: parsed.preferredRouteNotes ?? recording.notes
            )
        } catch {
            return nil
        }
    }

    func importRouteData(
        userID: String,
        sourceData: Data,
        fileDisplayName: String?,
        availableRegionsRoot: NavRegion?,
        fallbackRegionMetadata: RecordingRegionMetadata? = nil
    ) throws -> ImportedRecordingSaveResult {
        let imported = try importRouteBytes(
            sourceBytes: sourceData,
            fileDisplayName: fileDisplayName,
            availableRegionsRoot: availableRegionsRoot,
            fallbackRegionMetadata: fallbackRegionMetadata
        )
        let destinationURL = uniqueDestinationURL(userID: userID, requestedFileName: imported.requestedFileName)
        try fileManager.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        try sourceData.write(to: destinationURL, options: .atomic)

        let updatedAt = fileTimestamp(for: destinationURL) ?? imported.route.exportedAtEpochMilliseconds
        guard let regionMetadata = imported.route.regionMetadata else {
            throw RecordingGPXRepositoryError.noAvailableRegionContainsRoute
        }
        let recording = SavedRouteRecording(
            id: recordingID(for: destinationURL),
            name: imported.route.name,
            savedAtEpochMilliseconds: imported.route.exportedAtEpochMilliseconds,
            updatedAtEpochMilliseconds: max(updatedAt, imported.route.exportedAtEpochMilliseconds),
            backingFileURL: destinationURL,
            regionMetadata: regionMetadata,
            notes: imported.route.notes
        )
        try localMetadataStore.save(RecordingLocalMetadata(recordingID: recording.id, name: recording.name, savedAtEpochMilliseconds: recording.savedAtEpochMilliseconds, regionMetadata: recording.regionMetadata, notes: recording.notes), userID: userID)
        return ImportedRecordingSaveResult(recording: recording, usedFallbackRegionMetadata: imported.usedFallbackRegionMetadata)
    }

    func importRouteBytes(
        sourceBytes: Data,
        fileDisplayName: String?,
        availableRegionsRoot: NavRegion?,
        fallbackRegionMetadata: RecordingRegionMetadata? = nil
    ) throws -> ImportedRecordingPayload {
        let parsed: GPXDocumentModel
        do {
            parsed = try parseDocument(data: sourceBytes)
        } catch {
            throw RecordingGPXRepositoryError.invalidGPXFile
        }
        let points = parsed.flattenedPoints
        guard !points.isEmpty else {
            throw RecordingGPXRepositoryError.noValidTrackPoints
        }

        let importedName = parsed.importedRouteName(fileDisplayName: fileDisplayName)
        let resolvedRegionMetadata = try (parsed.recordingRegionMetadata?.regionID?.nilIfEmpty != nil
            ? parsed.recordingRegionMetadata
            : fallbackRegionMetadata ?? inferRouteRegionMetadata(points: points, availableRegionsRoot: availableRegionsRoot))
        let requestedFileName = fileDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? importedName
        let route = RecordedRoute(
            name: importedName,
            exportedAtEpochMilliseconds: parsed.importedRouteExportedAtEpochMilliseconds ?? Int64(Date().timeIntervalSince1970 * 1_000),
            recordedDurationMilliseconds: deriveRecordedRouteDurationMilliseconds(points),
            points: points,
            regionMetadata: resolvedRegionMetadata,
            notes: parsed.preferredRouteNotes ?? ""
        )
        return ImportedRecordingPayload(
            route: route,
            requestedFileName: requestedFileName,
            usedFallbackRegionMetadata: resolvedRegionMetadata?.source == Self.importInferredRegionSource
        )
    }

    private func uniqueDestinationURL(userID: String, requestedFileName _: String) -> URL {
        userRoutesDirectoryURL(userID: userID)
            .appendingPathComponent("\(UUID().uuidString).gpx", isDirectory: false)
    }

    func exportRecording(_ recording: SavedRouteRecording, to destinationURL: URL) throws {
        let data = try Data(contentsOf: recording.backingFileURL)
        let parent = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        try data.write(to: destinationURL, options: .atomic)
    }

    func exportRouteXML(_ route: RecordedRoute) -> String {
        GPXDocumentWriter.write(document: GPXDocumentModel.savedRoute(route))
    }

    private func userRoutesDirectoryURL(userID: String) -> URL {
        let directory = routesDirectoryURL().appendingPathComponent(stableKeyPart(userID), isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func stableKeyPart(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func listRouteFiles(in directories: [URL]) -> [URL] {
        directories.flatMap { directory in
            (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        }
        .filter { $0.pathExtension.lowercased() == "gpx" }
    }

    private func parseSavedRecording(fileURL: URL, userID: String?) -> SavedRouteRecording? {
        let recordingID = recordingID(for: fileURL)
        if let userID, let metadata = try? localMetadataStore.metadata(userID: userID, recordingID: recordingID) {
            let updatedAt = max(fileTimestamp(for: fileURL) ?? metadata.savedAtEpochMilliseconds, metadata.savedAtEpochMilliseconds)
            return SavedRouteRecording(id: recordingID, name: metadata.name, savedAtEpochMilliseconds: metadata.savedAtEpochMilliseconds, updatedAtEpochMilliseconds: updatedAt, backingFileURL: fileURL, regionMetadata: metadata.regionMetadata, notes: metadata.notes)
        }
        guard let parsed = try? readDocument(at: fileURL), let regionMetadata = parsed.recordingRegionMetadata else { return nil }
        let savedAt = parsed.preferredRouteTimeEpochMilliseconds ?? fileTimestamp(for: fileURL) ?? 0
        let updatedAt = max(fileTimestamp(for: fileURL) ?? savedAt, savedAt)
        return SavedRouteRecording(id: recordingID, name: parsed.preferredRouteName ?? fileURL.deletingPathExtension().lastPathComponent, savedAtEpochMilliseconds: savedAt, updatedAtEpochMilliseconds: updatedAt, backingFileURL: fileURL, regionMetadata: regionMetadata, notes: parsed.preferredRouteNotes ?? "")
    }

    private func recordingID(for fileURL: URL) -> String {
        fileURL.deletingPathExtension().lastPathComponent
    }

    private func migrateLegacyRecordingIfNeeded(fileURL: URL) -> URL {
        guard UUID(uuidString: recordingID(for: fileURL)) == nil else {
            return fileURL
        }

        let destinationURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(UUID().uuidString).gpx", isDirectory: false)
        do {
            try fileManager.moveItem(at: fileURL, to: destinationURL)
            return destinationURL
        } catch {
            return fileURL
        }
    }

    private func readDocument(at fileURL: URL) throws -> GPXDocumentModel {
        try parseDocument(data: Data(contentsOf: fileURL))
    }

    private func parseDocument(data: Data) throws -> GPXDocumentModel {
        let parser = XMLParser(data: data)
        let delegate = GPXDocumentParser()
        parser.delegate = delegate
        guard parser.parse(), let document = delegate.buildDocument() else {
            throw parser.parserError ?? RecordingGPXRepositoryError.invalidGPXFile
        }
        return document
    }

    private func write(document: GPXDocumentModel, to fileURL: URL) throws {
        let xml = GPXDocumentWriter.write(document: document)
        try xml.data(using: .utf8)?.write(to: fileURL, options: .atomic)
    }

    private func fileTimestamp(for fileURL: URL) -> Int64? {
        let attributes = try? fileManager.attributesOfItem(atPath: fileURL.path)
        guard let modified = attributes?[.modificationDate] as? Date else {
            return nil
        }
        return Int64(modified.timeIntervalSince1970 * 1_000)
    }

    private func sanitizeRouteFileStem(_ input: String?) -> String {
        (input ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    private func requireRecordingWritableByUser(userID: String, recording: SavedRouteRecording) throws {
        let parentURL = recording.backingFileURL.deletingLastPathComponent().standardizedFileURL
        let routesRoot = routesDirectoryURL().standardizedFileURL
        let userDirectory = userRoutesDirectoryURL(userID: userID).standardizedFileURL
        guard parentURL == routesRoot || parentURL == userDirectory else {
            throw RecordingGPXRepositoryError.recordingNotWritableForCurrentUser
        }
    }

    private func inferRouteRegionMetadata(
        points: [RecordedTrackPoint],
        availableRegionsRoot: NavRegion?
    ) throws -> RecordingRegionMetadata {
        guard let matchedRegion = findMatchingLeafRegion(
            routeStart: points.first,
            routeEnd: points.last,
            root: availableRegionsRoot
        ) else {
            throw RecordingGPXRepositoryError.noAvailableRegionContainsRoute
        }
        return RecordingRegionMetadata(
            regionID: matchedRegion.id,
            regionName: matchedRegion.name,
            regionSlug: slugifyRegionValue(matchedRegion.name.isEmpty ? matchedRegion.id : matchedRegion.name),
            source: Self.importInferredRegionSource,
            bounds: matchedRegion.bounds.map { RecordingRegionBounds($0) }
        )
    }

    private func findMatchingLeafRegion(
        routeStart: RecordedTrackPoint?,
        routeEnd: RecordedTrackPoint?,
        root: NavRegion?
    ) -> NavRegion? {
        guard let routeStart, let routeEnd, let root else {
            return nil
        }
        return flattenLeafRegions(root).first { region in
            guard let bounds = region.bounds, !region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
            return bounds.contains(latitude: routeStart.latitude, longitude: routeStart.longitude) &&
                bounds.contains(latitude: routeEnd.latitude, longitude: routeEnd.longitude)
        }
    }

    private func flattenLeafRegions(_ region: NavRegion) -> [NavRegion] {
        if region.subRegions.isEmpty {
            return [region]
        }
        return region.subRegions.flatMap(flattenLeafRegions)
    }

    private func slugifyRegionValue(_ value: String?) -> String? {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9_-]+", with: "_", options: .regularExpression)
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            .nilIfEmpty
    }

    fileprivate static func parseTimestamp(_ value: String?) -> Int64? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return iso8601Formatter.date(from: trimmed).map { Int64($0.timeIntervalSince1970 * 1_000) }
    }

    fileprivate static func formatTimestamp(_ epochMilliseconds: Int64?) -> String? {
        guard let epochMilliseconds, epochMilliseconds > 0 else {
            return nil
        }
        return iso8601Formatter.string(from: Date(timeIntervalSince1970: TimeInterval(epochMilliseconds) / 1_000))
    }
}

private struct GPXMetadataModel: Equatable {
    var name: String?
    var description: String?
    var timeEpochMilliseconds: Int64?
    var bounds: RecordingRegionBounds?
}

private struct GPXTrackModel: Equatable {
    var name: String?
    var description: String?
    var segments: [[RecordedTrackPoint]]
}

private struct GPXDocumentModel: Equatable {
    var metadata: GPXMetadataModel
    var tracks: [GPXTrackModel]
    var recordingRegionMetadata: RecordingRegionMetadata?

    var flattenedPoints: [RecordedTrackPoint] {
        tracks.flatMap { $0.segments.flatMap { $0 } }
    }

    var preferredRouteName: String? {
        tracks.first?.name?.nilIfEmpty ?? metadata.name?.nilIfEmpty
    }

    var preferredRouteNotes: String? {
        tracks.first?.description?.nilIfEmpty
    }

    var preferredRouteTimeEpochMilliseconds: Int64? {
        metadata.timeEpochMilliseconds ?? deriveRecordedRouteStartTimeEpochMilliseconds(flattenedPoints)
    }

    var importedRouteExportedAtEpochMilliseconds: Int64? {
        metadata.timeEpochMilliseconds ?? deriveRecordedRouteStartTimeEpochMilliseconds(flattenedPoints)
    }

    func importedRouteName(fileDisplayName: String?) -> String {
        let trimmedFileDisplayName = fileDisplayName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return preferredRouteName
            ?? trimmedFileDisplayName?.nilIfEmpty?.replacingOccurrences(of: ".gpx", with: "", options: [.caseInsensitive, .anchored])
            ?? "Imported route"
    }

    static func savedRoute(_ route: RecordedRoute) -> GPXDocumentModel {
        GPXDocumentModel(
            metadata: GPXMetadataModel(
                name: route.name,
                description: buildMetadataDescription(route.regionMetadata),
                timeEpochMilliseconds: route.repositoryDerivedStartTimeEpochMilliseconds ?? route.exportedAtEpochMilliseconds,
                bounds: route.repositoryDerivedBounds
            ),
            tracks: [GPXTrackModel(name: route.name, description: route.notes.nilIfEmpty, segments: [route.points])],
            recordingRegionMetadata: route.regionMetadata
        )
    }

    static func importedRoute(
        _ route: RecordedRoute,
        preservedMetadataDescription: String?
    ) -> GPXDocumentModel {
        GPXDocumentModel(
            metadata: GPXMetadataModel(
                name: route.name,
                description: preservedMetadataDescription?.nilIfEmpty,
                timeEpochMilliseconds: route.repositoryDerivedStartTimeEpochMilliseconds ?? route.exportedAtEpochMilliseconds,
                bounds: route.repositoryDerivedBounds
            ),
            tracks: [GPXTrackModel(name: route.name, description: route.notes.nilIfEmpty, segments: [route.points])],
            recordingRegionMetadata: route.regionMetadata
        )
    }

    func rewritingRouteInfo(
        routeName: String,
        routeNotes: String,
        fallbackRegionMetadata: RecordingRegionMetadata
    ) -> GPXDocumentModel {
        GPXDocumentModel(
            metadata: GPXMetadataModel(
                name: routeName,
                description: metadata.description,
                timeEpochMilliseconds: preferredRouteTimeEpochMilliseconds,
                bounds: deriveRouteBounds(from: flattenedPoints)
            ),
            tracks: tracks.isEmpty
                ? [GPXTrackModel(name: routeName, description: routeNotes.nilIfEmpty, segments: [flattenedPoints])]
                : tracks.map { track in
                    GPXTrackModel(name: routeName, description: routeNotes.nilIfEmpty, segments: track.segments)
                },
            recordingRegionMetadata: recordingRegionMetadata ?? fallbackRegionMetadata
        )
    }
}

private final class GPXDocumentParser: NSObject, XMLParserDelegate {
    private var metadata = GPXMetadataModel()
    private var tracks: [GPXTrackModel] = []
    private var currentTrack: GPXTrackModel?
    private var currentSegment: [RecordedTrackPoint] = []
    private var currentPoint: ParsedTrackPoint?
    private var currentText = ""
    private var path: [String] = []
    private var regionID: String?
    private var regionName: String?
    private var regionSlug: String?
    private var regionSource: String?
    private var regionMapOpenKey: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName, qualifiedName: qName)
        path.append(name)
        currentText = ""

        switch name {
        case "trk":
            currentTrack = GPXTrackModel(name: nil, description: nil, segments: [])
        case "trkseg":
            currentSegment = []
        case "trkpt":
            currentPoint = ParsedTrackPoint(
                latitude: Double(attributeDict["lat"] ?? ""),
                longitude: Double(attributeDict["lon"] ?? "")
            )
        case "bounds" where path.dropLast().last == "metadata":
            metadata.bounds = RecordingRegionBounds(
                north: Double(attributeDict["maxlat"] ?? "") ?? 0,
                east: Double(attributeDict["maxlon"] ?? "") ?? 0,
                south: Double(attributeDict["minlat"] ?? "") ?? 0,
                west: Double(attributeDict["minlon"] ?? "") ?? 0
            )
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = localName(elementName, qualifiedName: qName)
        let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch name {
        case "name" where path.starts(with: ["gpx", "metadata"]):
            metadata.name = value.nilIfEmpty
        case "desc" where path.starts(with: ["gpx", "metadata"]):
            metadata.description = value.nilIfEmpty
        case "time" where path.starts(with: ["gpx", "metadata"]):
            metadata.timeEpochMilliseconds = RecordingGPXRepository.parseTimestamp(value) ?? metadata.timeEpochMilliseconds
        case "name" where path.starts(with: ["gpx", "trk"]):
            currentTrack?.name = value.nilIfEmpty
        case "desc" where path.starts(with: ["gpx", "trk"]):
            currentTrack?.description = value.nilIfEmpty
        case "ele" where currentPoint != nil:
            currentPoint?.elevationMeters = Double(value)
        case "time" where currentPoint != nil:
            currentPoint?.timeEpochMilliseconds = RecordingGPXRepository.parseTimestamp(value) ?? 0
        case "speedMetersPerSecond" where currentPoint != nil:
            currentPoint?.speedMetersPerSecond = Double(value)
        case "bearingDegrees" where currentPoint != nil:
            currentPoint?.bearingDegrees = Double(value)
        case "horizontalAccuracyMeters" where currentPoint != nil:
            currentPoint?.horizontalAccuracyMeters = Double(value)
        case "verticalAccuracyMeters" where currentPoint != nil:
            currentPoint?.verticalAccuracyMeters = Double(value)
        case "id" where path.suffix(2) == ["region", "id"]:
            regionID = value.nilIfEmpty
        case "name" where path.suffix(2) == ["region", "name"]:
            regionName = value.nilIfEmpty
        case "slug" where path.suffix(2) == ["region", "slug"]:
            regionSlug = value.nilIfEmpty
        case "source" where path.suffix(2) == ["region", "source"]:
            regionSource = value.nilIfEmpty
        case "mapOpenKey" where path.suffix(2) == ["region", "mapOpenKey"]:
            regionMapOpenKey = value.nilIfEmpty
        case "trkpt":
            if let point = currentPoint?.resolvedPoint {
                currentSegment.append(point)
            }
            currentPoint = nil
        case "trkseg":
            currentTrack?.segments.append(currentSegment)
            currentSegment = []
        case "trk":
            if let currentTrack {
                tracks.append(currentTrack)
            }
            self.currentTrack = nil
        default:
            break
        }

        _ = path.popLast()
        currentText = ""
    }

    func buildDocument() -> GPXDocumentModel? {
        GPXDocumentModel(
            metadata: metadata,
            tracks: tracks,
            recordingRegionMetadata: regionSource?.nilIfEmpty.map {
                RecordingRegionMetadata(
                    regionID: regionID,
                    regionName: regionName,
                    regionSlug: regionSlug,
                    source: $0,
                    mapOpenKey: regionMapOpenKey
                )
            }
        )
    }

    private func localName(_ elementName: String, qualifiedName: String?) -> String {
        (qualifiedName ?? elementName).split(separator: ":").last.map(String.init) ?? elementName
    }
}

private struct ParsedTrackPoint {
    let latitude: Double?
    let longitude: Double?
    var timeEpochMilliseconds: Int64 = 0
    var elevationMeters: Double?
    var speedMetersPerSecond: Double?
    var bearingDegrees: Double?
    var horizontalAccuracyMeters: Double?
    var verticalAccuracyMeters: Double?

    var resolvedPoint: RecordedTrackPoint? {
        guard let latitude, let longitude else {
            return nil
        }
        return RecordedTrackPoint(
            latitude: latitude,
            longitude: longitude,
            timeEpochMilliseconds: timeEpochMilliseconds,
            elevationMeters: elevationMeters,
            speedMetersPerSecond: speedMetersPerSecond,
            bearingDegrees: bearingDegrees,
            horizontalAccuracyMeters: horizontalAccuracyMeters,
            verticalAccuracyMeters: verticalAccuracyMeters
        )
    }
}

private enum GPXDocumentWriter {
    static func write(document: GPXDocumentModel) -> String {
        var xml: [String] = []
        xml.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        xml.append("<gpx version=\"1.1\" creator=\"Yama\" xmlns=\"http://www.topografix.com/GPX/1/1\" xmlns:yama=\"\(RecordingGPXRepository.extensionsNamespace.xmlEscaped)\">")
        xml.append("  <metadata>")
        if let name = document.metadata.name?.nilIfEmpty {
            xml.append("    <name>\(name.xmlEscaped)</name>")
        }
        if let description = document.metadata.description?.nilIfEmpty {
            xml.append("    <desc>\(description.xmlEscaped)</desc>")
        }
        if let time = RecordingGPXRepository.formatTimestamp(document.metadata.timeEpochMilliseconds) {
            xml.append("    <time>\(time.xmlEscaped)</time>")
        }
        if let bounds = document.metadata.bounds {
            xml.append("    <bounds minlat=\"\(bounds.south)\" minlon=\"\(bounds.west)\" maxlat=\"\(bounds.north)\" maxlon=\"\(bounds.east)\" />")
        }
        if let region = document.recordingRegionMetadata {
            xml.append("    <extensions>")
            xml.append("      <yama:route>")
            xml.append("        <yama:region>")
            if let regionID = region.regionID?.nilIfEmpty {
                xml.append("          <yama:id>\(regionID.xmlEscaped)</yama:id>")
            }
            if let regionName = region.regionName?.nilIfEmpty {
                xml.append("          <yama:name>\(regionName.xmlEscaped)</yama:name>")
            }
            if let regionSlug = region.regionSlug?.nilIfEmpty {
                xml.append("          <yama:slug>\(regionSlug.xmlEscaped)</yama:slug>")
            }
            xml.append("          <yama:source>\(region.source.xmlEscaped)</yama:source>")
            if let mapOpenKey = region.mapOpenKey?.nilIfEmpty {
                xml.append("          <yama:mapOpenKey>\(mapOpenKey.xmlEscaped)</yama:mapOpenKey>")
            }
            xml.append("        </yama:region>")
            xml.append("      </yama:route>")
            xml.append("    </extensions>")
        }
        xml.append("  </metadata>")

        for track in document.tracks {
            xml.append("  <trk>")
            if let name = track.name?.nilIfEmpty {
                xml.append("    <name>\(name.xmlEscaped)</name>")
            }
            if let description = track.description?.nilIfEmpty {
                xml.append("    <desc>\(description.xmlEscaped)</desc>")
            }
            for segment in track.segments {
                xml.append("    <trkseg>")
                for point in segment {
                    xml.append("      <trkpt lat=\"\(point.latitude)\" lon=\"\(point.longitude)\">")
                    if let elevation = point.elevationMeters {
                        xml.append("        <ele>\(elevation)</ele>")
                    }
                    if let time = RecordingGPXRepository.formatTimestamp(point.timeEpochMilliseconds) {
                        xml.append("        <time>\(time.xmlEscaped)</time>")
                    }
                    let pointExtensions = pointExtensionsXML(point)
                    if !pointExtensions.isEmpty {
                        xml.append("        <extensions>")
                        pointExtensions.forEach { xml.append("          \($0)") }
                        xml.append("        </extensions>")
                    }
                    xml.append("      </trkpt>")
                }
                xml.append("    </trkseg>")
            }
            xml.append("  </trk>")
        }

        xml.append("</gpx>")
        return xml.joined(separator: "\n")
    }

    private static func pointExtensionsXML(_ point: RecordedTrackPoint) -> [String] {
        var parts: [String] = []
        if let speed = point.speedMetersPerSecond {
            parts.append("<yama:speedMetersPerSecond>\(speed)</yama:speedMetersPerSecond>")
        }
        if let bearing = point.bearingDegrees {
            parts.append("<yama:bearingDegrees>\(bearing)</yama:bearingDegrees>")
        }
        if let horizontalAccuracy = point.horizontalAccuracyMeters {
            parts.append("<yama:horizontalAccuracyMeters>\(horizontalAccuracy)</yama:horizontalAccuracyMeters>")
        }
        if let verticalAccuracy = point.verticalAccuracyMeters {
            parts.append("<yama:verticalAccuracyMeters>\(verticalAccuracy)</yama:verticalAccuracyMeters>")
        }
        return parts
    }
}

private func buildMetadataDescription(_ regionMetadata: RecordingRegionMetadata?) -> String? {
    guard let regionMetadata else {
        return nil
    }
    return [
        regionMetadata.regionName,
        regionMetadata.regionID.map { "id=\($0)" },
        "source=\(regionMetadata.source)"
    ]
    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
    .joined(separator: " | ")
    .nilIfEmpty
}

private func deriveRepositoryRecordedRouteStartTimeEpochMilliseconds(_ points: [RecordedTrackPoint]) -> Int64? {
    points.compactMap { $0.timeEpochMilliseconds > 0 ? $0.timeEpochMilliseconds : nil }.min()
}

private func deriveRecordedRouteDurationMilliseconds(_ points: [RecordedTrackPoint]) -> Int64? {
    let validTimes = points.compactMap { $0.timeEpochMilliseconds > 0 ? $0.timeEpochMilliseconds : nil }
    guard let minTime = validTimes.min(), let maxTime = validTimes.max(), maxTime > minTime else {
        return nil
    }
    return maxTime - minTime
}

private func deriveRouteBounds(from points: [RecordedTrackPoint]) -> RecordingRegionBounds? {
    guard let first = points.first else {
        return nil
    }
    var north = first.latitude
    var south = first.latitude
    var east = first.longitude
    var west = first.longitude

    for point in points.dropFirst() {
        north = max(north, point.latitude)
        south = min(south, point.latitude)
        east = max(east, point.longitude)
        west = min(west, point.longitude)
    }

    return RecordingRegionBounds(north: north, east: east, south: south, west: west)
}

private extension RecordedRoute {
    var repositoryDerivedStartTimeEpochMilliseconds: Int64? {
        deriveRepositoryRecordedRouteStartTimeEpochMilliseconds(points)
    }

    var repositoryDerivedBounds: RecordingRegionBounds? {
        deriveRouteBounds(from: points)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }

    var xmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
