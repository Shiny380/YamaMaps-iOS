import Foundation
import Testing
@testable import yama

struct RecordingGPXRepositoryTests {
    @Test func defaultAndNormalizedFileNamesAreDeterministic() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)

        let timeZone = try #require(TimeZone(secondsFromGMT: 0))
        #expect(repository.buildDefaultRouteTitle(
            exportedAtEpochMilliseconds: 1_710_000_000_000,
            regionName: "Snowy Mountains",
            timeZone: timeZone
        ) == "09-03-2024 16:00 Snowy Mountains")
        #expect(repository.buildFileName(
            title: "09-03-2024 16:00 Snowy Mountains"
        ) == "09_03_2024_16_00_snowy_mountains")
        #expect(repository.resolveRouteTitle(
            requestedTitle: "   ",
            exportedAtEpochMilliseconds: 1_710_000_000_000,
            regionName: "Snowy Mountains",
            timeZone: timeZone
        ) == "09-03-2024 16:00 Snowy Mountains")
        #expect(repository.buildDefaultRouteTitle(
            exportedAtEpochMilliseconds: 1_710_000_000_000,
            regionName: nil,
            timeZone: timeZone
        ) == "09-03-2024 16:00 Region")
        #expect(repository.resolveRouteTitle(
            requestedTitle: " Morning Ride ",
            exportedAtEpochMilliseconds: 1_710_000_000_000,
            regionName: "Snowy Mountains"
        ) == "Morning Ride")
        #expect(repository.sanitizeRouteFileName("   ") == "route.gpx")
        #expect(repository.sanitizeRouteFileName(" My Route 01!!.gpx ") == "my_route_01.gpx")
    }

    @Test func saveRouteWritesIntoUserScopedFolderAndListFiltersByRegion() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let older = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Older Route", exportedAt: 1_700_000_000_000, regionID: "region-1"),
            requestedFileName: "older-route"
        )
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000_000 / 1_000)], ofItemAtPath: older.path)

        let newer = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Newer Route", exportedAt: 1_900_000_000_000, regionID: "region-1"),
            requestedFileName: "newer-route"
        )
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_900_000_000_000 / 1_000)], ofItemAtPath: newer.path)

        let recordings = repository.listSavedRecordings(userID: "user-1", regionID: "region-1")
        let newerContents = try String(contentsOf: newer, encoding: .utf8)

        #expect(newer.deletingLastPathComponent().lastPathComponent != "routes")
        #expect(recordings.map(\.name) == ["Newer Route", "Older Route"])
        #expect(recordings.allSatisfy { $0.regionMetadata.regionID == "region-1" })
        #expect(newerContents.contains("<yama:route>"))
        #expect(newerContents.contains("<yama:id>region-1</yama:id>"))
        #expect(newerContents.contains("<trkpt lat=\"-36.0\" lon=\"148.0\">"))
    }

    @Test func saveRouteDoesNotReuseDeletedSyncStatePath() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let first = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Morning", exportedAt: 1_700_000_000_000, regionID: "region-1"),
            requestedFileName: "morning"
        )
        let second = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Morning", exportedAt: 1_700_000_001_000, regionID: "region-1"),
            requestedFileName: "morning"
        )

        #expect(first != second)
        #expect(UUID(uuidString: first.deletingPathExtension().lastPathComponent) != nil)
        #expect(UUID(uuidString: second.deletingPathExtension().lastPathComponent) != nil)
    }

    @Test func deleteAllSavedRecordingsRemovesOnlyRequestedUserData() throws {
        let repository = RecordingGPXRepository(filesDirectoryURL: try temporaryDirectory())
        _ = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Mine", exportedAt: 1_700_000_000_000, regionID: "region-1"),
            requestedFileName: "mine"
        )
        _ = try repository.saveRoute(
            userID: "user-2",
            route: makeRoute(name: "Theirs", exportedAt: 1_700_000_000_000, regionID: "region-1"),
            requestedFileName: "theirs"
        )

        try repository.deleteAllSavedRecordings(userID: "user-1")

        #expect(repository.listAllSavedRecordings(forUserID: "user-1").isEmpty)
        #expect(repository.listAllSavedRecordings(forUserID: "user-2").map(\.name) == ["Theirs"])
    }

    @Test func updateSavedRecordingInfoPreservesIDAndRewritesNotes() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        _ = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Old Route", exportedAt: 1_800_000_000_000, regionID: "region-1", notes: "Old notes"),
            requestedFileName: "old_route"
        )
        let original = try #require(repository.listSavedRecordings(userID: "user-1", regionID: "region-1").first)

        let updated = try repository.updateSavedRecordingInfo(
            userID: "user-1",
            recording: original,
            requestedName: " Scenic Route 01 ",
            requestedNotes: "Water near creek"
        )
        let reparsed = try #require(repository.loadSavedRoute(updated))
        let contents = try String(contentsOf: updated.backingFileURL, encoding: .utf8)

        #expect(updated.backingFileURL == original.backingFileURL)
        #expect(updated.id == original.id)
        #expect(updated.name == "Scenic Route 01")
        #expect(updated.notes == "Water near creek")
        #expect(reparsed.name == "Scenic Route 01")
        #expect(contents.contains("<metadata>\n    <name>Scenic Route 01</name>"))
        #expect(contents.contains("<trk>\n    <name>Scenic Route 01</name>"))
        #expect(reparsed.notes == "Water near creek")
        #expect(contents.contains("<desc>Water near creek</desc>"))
    }

    @Test func loadSavedRoutePrefersTrackNameAndDerivesTimeAndDurationFromPoints() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let fileURL = repository.routesDirectoryURL().appendingPathComponent("precedence.gpx")
        try """
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>Metadata Name</name>
            <time>not-a-time</time>
          </metadata>
          <trk>
            <name>Track Name</name>
            <trkseg>
              <trkpt lat="-36.0" lon="148.0"><time>2024-03-09T16:00:00Z</time></trkpt>
              <trkpt lat="-36.1" lon="148.1"><time>2024-03-09T16:00:45Z</time></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """.write(to: fileURL, atomically: true, encoding: .utf8)

        let route = try #require(repository.loadSavedRoute(
            SavedRouteRecording(
                id: fileURL.path,
                name: "Fallback Name",
                savedAtEpochMilliseconds: 123,
                updatedAtEpochMilliseconds: 123,
                backingFileURL: fileURL,
                regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region 1", regionSlug: "region-1", source: "online")
            )
        ))

        #expect(route.name == "Track Name")
        #expect(route.exportedAtEpochMilliseconds == 1_710_000_000_000)
        #expect(route.recordedDurationMilliseconds == 45_000)
    }

    @Test func importRouteBytesInfersLeafRegionAndUsesTrackDescriptionNotes() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)

        let imported = try repository.importRouteBytes(
            sourceBytes: Data("""
            <gpx version="1.1" creator="ThirdParty">
              <metadata>
                <name>Track Name</name>
                <time>2024-03-09T16:00:00Z</time>
              </metadata>
              <trk>
                <name>Track Name</name>
                <desc>Track note</desc>
                <trkseg>
                  <trkpt lat="-36.0" lon="148.0"><time>2024-03-09T16:00:00Z</time></trkpt>
                  <trkpt lat="-36.0005" lon="148.0005"><time>2024-03-09T16:00:30Z</time></trkpt>
                </trkseg>
              </trk>
            </gpx>
            """.utf8),
            fileDisplayName: "third-party.gpx",
            availableRegionsRoot: NavRegion(
                id: "broad-region",
                name: "Broad Region",
                bounds: RegionBounds(north: -35.0, east: 149.0, south: -37.0, west: 147.0),
                available: true,
                subRegions: [
                    NavRegion(
                        id: "target-leaf",
                        name: "Target Leaf",
                        bounds: RegionBounds(north: -35.5, east: 148.5, south: -36.5, west: 147.5),
                        available: true,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    )
                ],
                availableStyleIDs: [],
                defaultStyleID: nil,
                info: nil
            )
        )

        #expect(imported.route.name == "Track Name")
        #expect(imported.route.notes == "Track note")
        #expect(imported.route.regionMetadata?.regionID == "target-leaf")
        #expect(imported.route.regionMetadata?.source == RecordingGPXRepository.importInferredRegionSource)
        #expect(imported.requestedFileName == "third-party.gpx")
        #expect(imported.usedFallbackRegionMetadata)
    }

    @Test func importRouteBytesUsesProvidedFallbackRegionBeforeTrackInference() throws {
        let repository = RecordingGPXRepository(filesDirectoryURL: try temporaryDirectory())
        let fallback = RecordingRegionMetadata(
            regionID: "summary-region",
            regionName: "Summary Region",
            regionSlug: "summary-region",
            source: RecordingGPXRepository.importInferredRegionSource
        )

        let imported = try repository.importRouteBytes(
            sourceBytes: Data("""
            <gpx version="1.1" creator="ThirdParty"><trk><trkseg>
              <trkpt lat="-36.0" lon="148.0"/><trkpt lat="-36.1" lon="148.1"/>
            </trkseg></trk></gpx>
            """.utf8),
            fileDisplayName: "cloud.gpx",
            availableRegionsRoot: nil,
            fallbackRegionMetadata: fallback
        )

        #expect(imported.route.regionMetadata == fallback)
    }

    @Test func importRouteBytesKeepsEmbeddedRegionBeforeSummaryFallback() throws {
        let repository = RecordingGPXRepository(filesDirectoryURL: try temporaryDirectory())
        let fallback = RecordingRegionMetadata(
            regionID: "summary-region",
            regionName: "Summary Region",
            regionSlug: "summary-region",
            source: RecordingGPXRepository.importInferredRegionSource
        )

        let imported = try repository.importRouteBytes(
            sourceBytes: Data(makeSerializedRoute(name: "Embedded", exportedAt: 1_700_000_000_000, regionID: "embedded-region").utf8),
            fileDisplayName: "cloud.gpx",
            availableRegionsRoot: nil,
            fallbackRegionMetadata: fallback
        )

        #expect(imported.route.regionMetadata?.regionID == "embedded-region")
    }

    @Test func deleteAndListAllSavedRecordingsStayUserScoped() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        _ = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "User Route", exportedAt: 1_800_000_000_000, regionID: "region-1"),
            requestedFileName: "user-route"
        )
        let sharedURL = repository.routesDirectoryURL().appendingPathComponent("shared-route.gpx")
        try makeSerializedRoute(name: "Shared Route", exportedAt: 1_700_000_000_000, regionID: "region-1").write(
            to: sharedURL,
            atomically: true,
            encoding: .utf8
        )

        let allUserRecordings = repository.listAllSavedRecordings(forUserID: "user-1")
        let regionRecordings = repository.listSavedRecordings(userID: "user-1", regionID: "region-1")
        let userRecording = try #require(allUserRecordings.first)
        let deleted = try repository.deleteSavedRecording(userID: "user-1", recording: userRecording)

        #expect(allUserRecordings.map(\.name) == ["User Route"])
        #expect(regionRecordings.map(\.name) == ["User Route", "Shared Route"])
        #expect(deleted)
        #expect(FileManager.default.fileExists(atPath: userRecording.backingFileURL.path) == false)
    }

    @Test func deleteSavedRecordingRejectsFilesOutsideWritableScopes() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let foreignDirectory = directory.appendingPathComponent("foreign", isDirectory: true)
        try FileManager.default.createDirectory(at: foreignDirectory, withIntermediateDirectories: true)
        let foreignURL = foreignDirectory.appendingPathComponent("route.gpx")
        try makeSerializedRoute(name: "Foreign Route", exportedAt: 1_800_000_000_000, regionID: "region-1").write(
            to: foreignURL,
            atomically: true,
            encoding: .utf8
        )
        let recording = SavedRouteRecording(
            id: foreignURL.path,
            name: "Foreign Route",
            savedAtEpochMilliseconds: 1_800_000_000_000,
            updatedAtEpochMilliseconds: 1_800_000_000_000,
            backingFileURL: foreignURL,
            regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region 1", regionSlug: "region-1", source: "online")
        )

        #expect(throws: RecordingGPXRepositoryError.recordingNotWritableForCurrentUser) {
            try repository.deleteSavedRecording(userID: "user-1", recording: recording)
        }
    }

    @Test func exportRecordingCopiesSavedFileBytes() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let sourceURL = try repository.saveRoute(
            userID: "user-1",
            route: makeRoute(name: "Exportable", exportedAt: 1_900_000_000_000, regionID: "region-1"),
            requestedFileName: "exportable"
        )
        let recording = try #require(repository.listSavedRecordings(userID: "user-1", regionID: "region-1").first)
        let destinationURL = directory.appendingPathComponent("exports/exported.gpx")

        try repository.exportRecording(recording, to: destinationURL)

        #expect(try Data(contentsOf: destinationURL) == Data(contentsOf: sourceURL))
        #expect(FileManager.default.fileExists(atPath: destinationURL.deletingLastPathComponent().path))
    }

    @Test func exportRecordingPreservesExistingSavedArtifactBytesWithoutReserializing() throws {
        let directory = try temporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let sourceURL = repository.routesDirectoryURL().appendingPathComponent("custom-export-source.gpx")
        let customGPX = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="ThirdParty" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata>
            <name>Custom Export Source</name>
            <time>2024-03-09T16:00:00Z</time>
            <extensions>
              <yama:route xmlns:yama="https://yama.example/gpx/extensions/v1">
                <yama:region>
                  <yama:id>region-1</yama:id>
                  <yama:name>Region 1</yama:name>
                  <yama:slug>region-1</yama:slug>
                  <yama:source>online</yama:source>
                </yama:region>
              </yama:route>
            </extensions>
          </metadata>
          <trk>
            <name>Custom Export Source</name>
            <desc>Preserve me exactly</desc>
            <trkseg>
              <trkpt lat="-36.0" lon="148.0"><time>2024-03-09T16:00:00Z</time></trkpt>
              <trkpt lat="-36.1" lon="148.1"><time>2024-03-09T16:00:30Z</time></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """
        try customGPX.write(to: sourceURL, atomically: true, encoding: .utf8)
        let recording = try #require(repository.listSavedRecordings(userID: nil, regionID: "region-1").first)
        let destinationURL = directory.appendingPathComponent("nested/exports/custom-export.gpx")

        try repository.exportRecording(recording, to: destinationURL)

        #expect(try String(contentsOf: destinationURL, encoding: .utf8) == customGPX)
    }
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func makeRoute(
    name: String,
    exportedAt: Int64,
    regionID: String,
    notes: String = ""
) -> RecordedRoute {
    RecordedRoute(
        name: name,
        exportedAtEpochMilliseconds: exportedAt,
        recordedDurationMilliseconds: 60_000,
        points: [
            RecordedTrackPoint(latitude: -36.0, longitude: 148.0, timeEpochMilliseconds: exportedAt),
            RecordedTrackPoint(latitude: -36.1, longitude: 148.1, timeEpochMilliseconds: exportedAt + 30_000)
        ],
        regionMetadata: RecordingRegionMetadata(regionID: regionID, regionName: "Region \(regionID)", regionSlug: regionID, source: "online"),
        notes: notes
    )
}

private func makeSerializedRoute(
    name: String,
    exportedAt: Int64,
    regionID: String,
    notes: String = ""
) -> String {
    let escapedName = name.replacingOccurrences(of: "&", with: "&amp;")
    let escapedNotes = notes.replacingOccurrences(of: "&", with: "&amp;")
    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <gpx version="1.1" creator="Yama" xmlns="http://www.topografix.com/GPX/1/1" xmlns:yama="https://yama.example/gpx/extensions/v1">
      <metadata>
        <name>\(escapedName)</name>
        <time>\(iso8601String(exportedAt))</time>
        <extensions>
          <yama:route>
            <yama:region>
              <yama:id>\(regionID)</yama:id>
              <yama:name>Region \(regionID)</yama:name>
              <yama:slug>\(regionID)</yama:slug>
              <yama:source>online</yama:source>
            </yama:region>
          </yama:route>
        </extensions>
      </metadata>
      <trk>
        <name>\(escapedName)</name>
        \(escapedNotes.isEmpty ? "" : "<desc>\(escapedNotes)</desc>")
        <trkseg>
          <trkpt lat="-36.0" lon="148.0"><time>\(iso8601String(exportedAt))</time></trkpt>
          <trkpt lat="-36.1" lon="148.1"><time>\(iso8601String(exportedAt + 30_000))</time></trkpt>
        </trkseg>
      </trk>
    </gpx>
    """
}

private func iso8601String(_ epochMilliseconds: Int64) -> String {
    ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(epochMilliseconds) / 1_000))
}
