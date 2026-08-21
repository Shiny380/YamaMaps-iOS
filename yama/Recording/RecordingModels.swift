import Foundation

enum RecordingStatus: String, Equatable, Sendable, Codable {
    case idle
    case recording
    case paused
}

enum RecordingInterruptionReason: String, Equatable, Sendable, Codable {
    case permissionLost
    case locationUnavailable
    case providerInterrupted
    case providerCallbackFailed
    case locationRequestFailed
}

struct RecordingRegionBounds: Equatable, Sendable, Codable {
    let north: Double
    let east: Double
    let south: Double
    let west: Double

    init(north: Double, east: Double, south: Double, west: Double) {
        self.north = north
        self.east = east
        self.south = south
        self.west = west
    }

    init(_ bounds: RegionBounds) {
        self.init(
            north: bounds.north,
            east: bounds.east,
            south: bounds.south,
            west: bounds.west
        )
    }
}

struct RecordingRegionMetadata: Equatable, Sendable, Codable {
    let regionID: String?
    let regionName: String?
    let regionSlug: String?
    let source: String
    let mapOpenKey: String?
    let bounds: RecordingRegionBounds?

    init(
        regionID: String?,
        regionName: String?,
        regionSlug: String?,
        source: String,
        mapOpenKey: String? = nil,
        bounds: RecordingRegionBounds? = nil
    ) {
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.regionName = regionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.regionSlug = regionSlug?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mapOpenKey = mapOpenKey?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.bounds = bounds
    }
}

struct RecordedTrackPoint: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double
    let timeEpochMilliseconds: Int64
    let elevationMeters: Double?
    let barometricRelativeAltitudeMeters: Double?
    let speedMetersPerSecond: Double?
    let bearingDegrees: Double?
    let horizontalAccuracyMeters: Double?
    let verticalAccuracyMeters: Double?

    init(
        latitude: Double,
        longitude: Double,
        timeEpochMilliseconds: Int64,
        elevationMeters: Double? = nil,
        barometricRelativeAltitudeMeters: Double? = nil,
        speedMetersPerSecond: Double? = nil,
        bearingDegrees: Double? = nil,
        horizontalAccuracyMeters: Double? = nil,
        verticalAccuracyMeters: Double? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.timeEpochMilliseconds = timeEpochMilliseconds
        self.elevationMeters = elevationMeters.flatMap { $0.isFinite ? $0 : nil }
        self.barometricRelativeAltitudeMeters = barometricRelativeAltitudeMeters.flatMap { $0.isFinite ? $0 : nil }
        self.speedMetersPerSecond = speedMetersPerSecond.flatMap { $0.isFinite ? $0 : nil }
        self.bearingDegrees = bearingDegrees.flatMap { $0.isFinite ? $0 : nil }
        self.horizontalAccuracyMeters = horizontalAccuracyMeters.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
        self.verticalAccuracyMeters = verticalAccuracyMeters.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
    }

    func updatingElevationMeters(_ elevationMeters: Double?) -> RecordedTrackPoint {
        RecordedTrackPoint(
            latitude: latitude,
            longitude: longitude,
            timeEpochMilliseconds: timeEpochMilliseconds,
            elevationMeters: elevationMeters,
            barometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters,
            speedMetersPerSecond: speedMetersPerSecond,
            bearingDegrees: bearingDegrees,
            horizontalAccuracyMeters: horizontalAccuracyMeters,
            verticalAccuracyMeters: verticalAccuracyMeters
        )
    }
}

struct RecordedRoute: Equatable, Sendable, Codable {
    let name: String
    let exportedAtEpochMilliseconds: Int64
    let recordedDurationMilliseconds: Int64?
    let points: [RecordedTrackPoint]
    let regionMetadata: RecordingRegionMetadata?
    let notes: String

    init(
        name: String,
        exportedAtEpochMilliseconds: Int64,
        recordedDurationMilliseconds: Int64?,
        points: [RecordedTrackPoint],
        regionMetadata: RecordingRegionMetadata? = nil,
        notes: String = ""
    ) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.exportedAtEpochMilliseconds = exportedAtEpochMilliseconds
        self.recordedDurationMilliseconds = recordedDurationMilliseconds
        self.points = points
        self.regionMetadata = regionMetadata
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SavedRouteRecording: Equatable, Sendable, Codable, Identifiable {
    let id: String
    let name: String
    let savedAtEpochMilliseconds: Int64
    let updatedAtEpochMilliseconds: Int64
    let backingFileURL: URL
    let regionMetadata: RecordingRegionMetadata
    let notes: String

    init(
        id: String,
        name: String,
        savedAtEpochMilliseconds: Int64,
        updatedAtEpochMilliseconds: Int64,
        backingFileURL: URL,
        regionMetadata: RecordingRegionMetadata,
        notes: String = ""
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.savedAtEpochMilliseconds = savedAtEpochMilliseconds
        self.updatedAtEpochMilliseconds = updatedAtEpochMilliseconds
        self.backingFileURL = backingFileURL
        self.regionMetadata = regionMetadata
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SavedRecordingDisplayPayload: Equatable, Sendable, Codable {
    let recording: SavedRouteRecording
    let recordingID: String
    let regionID: String?
    let name: String
    let notes: String
    let recordedDurationMilliseconds: Int64?
    let points: [RecordedTrackPoint]
    let startTrackingAfterDisplay: Bool

    init(
        recording: SavedRouteRecording,
        recordedDurationMilliseconds: Int64?,
        points: [RecordedTrackPoint],
        startTrackingAfterDisplay: Bool = false
    ) {
        self.recording = recording
        self.recordingID = recording.id
        self.regionID = recording.regionMetadata.regionID
        self.name = recording.name
        self.notes = recording.notes
        self.recordedDurationMilliseconds = recordedDurationMilliseconds
        self.points = points
        self.startTrackingAfterDisplay = startTrackingAfterDisplay
    }

    var pointCount: Int {
        points.count
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
