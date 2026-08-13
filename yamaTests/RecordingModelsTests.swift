import Foundation
import Testing
@testable import yama

struct RecordingModelsTests {
    @Test func savedRouteRecordingNormalizesFields() throws {
        let recording = SavedRouteRecording(
            id: " rec-1 ",
            name: " Morning Run ",
            savedAtEpochMilliseconds: 100,
            updatedAtEpochMilliseconds: 200,
            backingFileURL: try #require(URL(string: "file:///tmp/run.gpx")),
            regionMetadata: RecordingRegionMetadata(
                regionID: " region-1 ",
                regionName: " Region One ",
                regionSlug: " region_one ",
                source: " offline ",
                mapOpenKey: " offline:pack-1 "
            ),
            notes: " steady pace "
        )

        #expect(recording.id == "rec-1")
        #expect(recording.name == "Morning Run")
        #expect(recording.regionMetadata.regionID == "region-1")
        #expect(recording.regionMetadata.regionName == "Region One")
        #expect(recording.regionMetadata.regionSlug == "region_one")
        #expect(recording.regionMetadata.source == "offline")
        #expect(recording.regionMetadata.mapOpenKey == "offline:pack-1")
        #expect(recording.notes == "steady pace")
    }

    @Test func savedRecordingDisplayPayloadCarriesRecordingDisplayFields() throws {
        let recording = SavedRouteRecording(
            id: "rec-1",
            name: "Morning Run",
            savedAtEpochMilliseconds: 100,
            updatedAtEpochMilliseconds: 200,
            backingFileURL: try #require(URL(string: "file:///tmp/run.gpx")),
            regionMetadata: RecordingRegionMetadata(
                regionID: "region-1",
                regionName: "Region One",
                regionSlug: "region_one",
                source: "online"
            ),
            notes: "steady pace"
        )
        let payload = SavedRecordingDisplayPayload(
            recording: recording,
            recordedDurationMilliseconds: 300,
            points: [
                RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1),
                RecordedTrackPoint(latitude: -35.9, longitude: 148.1, timeEpochMilliseconds: 2)
            ],
            startTrackingAfterDisplay: true
        )

        #expect(payload.recording == recording)
        #expect(payload.recordingID == "rec-1")
        #expect(payload.regionID == "region-1")
        #expect(payload.name == "Morning Run")
        #expect(payload.notes == "steady pace")
        #expect(payload.recordedDurationMilliseconds == 300)
        #expect(payload.pointCount == 2)
        #expect(payload.startTrackingAfterDisplay)
    }
}
