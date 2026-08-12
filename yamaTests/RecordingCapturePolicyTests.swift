import Testing
@testable import yama

struct RecordingCapturePolicyTests {
    @Test func capturePolicyKeepsValidPointsAndDropsBadOnes() {
        let previous = RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 1_000,
            horizontalAccuracyMeters: 5
        )

        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: -36,
                longitude: 148.0002,
                timeEpochMilliseconds: 3_000,
                horizontalAccuracyMeters: 8
            ),
            nowEpochMilliseconds: 5_000
        ))
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: .nan,
                longitude: 148.1,
                timeEpochMilliseconds: 3_000
            ),
            nowEpochMilliseconds: 5_000
        ) == false)
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: -36,
                longitude: 148,
                timeEpochMilliseconds: 1_200,
                horizontalAccuracyMeters: 4
            ),
            nowEpochMilliseconds: 5_000
        ) == false)
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: -36,
                longitude: 148.0002,
                timeEpochMilliseconds: 3_000,
                horizontalAccuracyMeters: 101
            ),
            nowEpochMilliseconds: 5_000
        ) == false)
    }

    @Test func capturePolicyAcceptsAccuracyAt100Meters() {
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: nil,
            candidatePoint: RecordedTrackPoint(
                latitude: -36,
                longitude: 148,
                timeEpochMilliseconds: 1_000,
                horizontalAccuracyMeters: 100
            ),
            nowEpochMilliseconds: 2_000
        ))
    }

    @Test func capturePolicyRejectsStaleAndDuplicateishPoints() {
        let previous = RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 2_000,
            horizontalAccuracyMeters: 3
        )

        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: previous,
            nowEpochMilliseconds: 3_000
        ) == false)
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: previous.latitude,
                longitude: 148.000001,
                timeEpochMilliseconds: 2_500,
                horizontalAccuracyMeters: previous.horizontalAccuracyMeters
            ),
            nowEpochMilliseconds: 3_000
        ) == false)
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previous,
            candidatePoint: RecordedTrackPoint(
                latitude: previous.latitude,
                longitude: 148.000001,
                timeEpochMilliseconds: 3_500,
                horizontalAccuracyMeters: previous.horizontalAccuracyMeters
            ),
            nowEpochMilliseconds: 4_000
        ))
    }

    @Test func capturePolicyRejectsStalePointTimestamp() {
        #expect(RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: nil,
            candidatePoint: RecordedTrackPoint(
                latitude: -36,
                longitude: 148,
                timeEpochMilliseconds: 1_000
            ),
            nowEpochMilliseconds: 20_000
        ) == false)
    }

    @Test func distanceMetersIsStableForNearbyPoints() {
        let start = RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 1_000
        )
        let end = RecordedTrackPoint(
            latitude: -36,
            longitude: 148.0002,
            timeEpochMilliseconds: 2_000
        )

        #expect(abs(RecordingCapturePolicy.distanceMeters(from: start, to: end) - 17.99) < 0.2)
    }
}
