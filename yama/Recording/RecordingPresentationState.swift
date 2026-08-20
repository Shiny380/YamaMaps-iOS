import Foundation

enum RecordingPresentationStatus: Equatable, Sendable {
    case recording
    case paused
}

enum RecordingPresentationPrimaryAction: Equatable, Sendable {
    case start
    case resume
    case pause
}

struct RecordingPresentationState: Equatable, Sendable {
    let status: RecordingPresentationStatus
    let message: String
    let primaryAction: RecordingPresentationPrimaryAction
    let accumulatedRecordedMilliseconds: Int64
    let activeRecordingStartedElapsedRealtimeMilliseconds: Int64?
    let routeTotals: RecordingRouteTotals
    let hasRecordedPoints: Bool

    init(
        status: RecordingPresentationStatus,
        message: String,
        primaryAction: RecordingPresentationPrimaryAction,
        accumulatedRecordedMilliseconds: Int64,
        activeRecordingStartedElapsedRealtimeMilliseconds: Int64?,
        routeTotals: RecordingRouteTotals = .init(),
        hasRecordedPoints: Bool = false
    ) {
        self.status = status
        self.message = message
        self.primaryAction = primaryAction
        self.accumulatedRecordedMilliseconds = accumulatedRecordedMilliseconds
        self.activeRecordingStartedElapsedRealtimeMilliseconds = activeRecordingStartedElapsedRealtimeMilliseconds
        self.routeTotals = routeTotals
        self.hasRecordedPoints = hasRecordedPoints
    }
}

func resolveRecordingPresentationState(_ snapshot: RecordingSessionSnapshot) -> RecordingPresentationState {
    let isRecording = snapshot.status == .recording
    return RecordingPresentationState(
        status: isRecording ? .recording : .paused,
        message: isRecording
            ? snapshot.recordingWarningMessage ?? "Recording in progress"
            : snapshot.status == .paused
                ? snapshot.interruptionMessage ?? "Recording paused"
                : "Recording ready",
        primaryAction: isRecording ? .pause : (snapshot.points.isEmpty ? .start : .resume),
        accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
        activeRecordingStartedElapsedRealtimeMilliseconds: isRecording
            ? snapshot.activeRecordingStartedElapsedRealtimeMilliseconds
            : nil,
        routeTotals: snapshot.routeTotals,
        hasRecordedPoints: !snapshot.points.isEmpty
    )
}

@MainActor
protocol RecordingPresentationPublishing: AnyObject {
    func publish(_ state: RecordingPresentationState) async
    func clear() async
}
