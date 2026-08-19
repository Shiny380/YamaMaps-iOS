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
            : nil
    )
}

@MainActor
protocol RecordingPresentationPublishing: AnyObject {
    func publish(_ state: RecordingPresentationState) async
    func clear() async
}
