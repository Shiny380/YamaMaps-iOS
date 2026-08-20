import Testing
@testable import yama

struct RecordingPresentationStateTests {
    @Test func presentationStateCarriesLiveRouteTotals() {
        let snapshot = RecordingSessionSnapshot(
            status: .recording,
            points: [RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1)],
            routeTotals: RecordingRouteTotals(
                totalDistanceMeters: 1_234,
                totalAscentMeters: 56,
                totalDescentMeters: 34
            ),
            accumulatedRecordedMilliseconds: 60_000,
            activeRecordingStartedElapsedRealtimeMilliseconds: 1
        )

        let state = resolveRecordingPresentationState(snapshot)

        #expect(state.hasRecordedPoints)
        #expect(state.routeTotals.totalDistanceMeters == 1_234)
        #expect(state.routeTotals.totalAscentMeters == 56)
        #expect(state.routeTotals.totalDescentMeters == 34)
    }

    @Test func routeTotalChangesProduceNewPresentationState() {
        let base = RecordingPresentationState(
            status: .recording,
            message: "Recording in progress",
            primaryAction: .pause,
            accumulatedRecordedMilliseconds: 60_000,
            activeRecordingStartedElapsedRealtimeMilliseconds: 1,
            routeTotals: .init(totalDistanceMeters: 100),
            hasRecordedPoints: true
        )
        let updated = RecordingPresentationState(
            status: .recording,
            message: "Recording in progress",
            primaryAction: .pause,
            accumulatedRecordedMilliseconds: 60_000,
            activeRecordingStartedElapsedRealtimeMilliseconds: 1,
            routeTotals: .init(totalDistanceMeters: 101),
            hasRecordedPoints: true
        )

        #expect(base != updated)
    }

    @Test func presentationStateClearsPointFlagForEmptyRoute() {
        let state = resolveRecordingPresentationState(RecordingSessionSnapshot())

        #expect(state.hasRecordedPoints == false)
        #expect(state.routeTotals.totalDistanceMeters == 0)
        #expect(state.routeTotals.totalAscentMeters == 0)
        #expect(state.routeTotals.totalDescentMeters == 0)
    }
}
