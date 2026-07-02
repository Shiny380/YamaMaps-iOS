import Foundation
import Testing
@testable import yama

struct RecordingExportFlowTests {
    @Test func resolveRecordingExportFileNamePrefersBackingFileName() {
        let recording = savedRecording(
            name: "Morning Walk",
            backingFileURL: URL(fileURLWithPath: "/tmp/custom-export-source.gpx")
        )

        #expect(resolveRecordingExportFileName(recording) == "custom-export-source.gpx")
    }

    @Test func resolveRecordingExportFileNameFallsBackToRecordingName() throws {
        let recording = savedRecording(
            name: "Morning Walk",
            backingFileURL: try #require(URL(string: "file://"))
        )

        #expect(resolveRecordingExportFileName(recording) == "Morning Walk.gpx")
    }

    @Test func buildRecordingExportDocumentCopiesStoredGpxBytes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let sourceURL = repository.routesDirectoryURL().appendingPathComponent("custom-export-source.gpx")
        try FileManager.default.createDirectory(at: sourceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let originalXML = """
        <gpx version=\"1.1\"><trk><name>Custom</name></trk></gpx>
        """
        try originalXML.write(to: sourceURL, atomically: true, encoding: .utf8)

        let recording = savedRecording(
            name: "Morning Walk",
            backingFileURL: sourceURL
        )

        let document = try buildRecordingExportDocument(recording, repository: repository)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: document.fileURL.deletingLastPathComponent())
        }

        #expect(document.fileName == "custom-export-source.gpx")
        #expect(try String(contentsOf: document.fileURL, encoding: .utf8) == originalXML)
    }
}

private func savedRecording(name: String, backingFileURL: URL) -> SavedRouteRecording {
    SavedRouteRecording(
        id: "route-1",
        name: name,
        savedAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 2,
        backingFileURL: backingFileURL,
        regionMetadata: RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Region 1",
            regionSlug: "region-1",
            source: "test",
            mapOpenKey: "online:region-1",
            bounds: nil
        )
    )
}
