import Foundation
import Observation

struct RecordingSessionSnapshot: Equatable, Sendable, Codable {
    let status: RecordingStatus
    let points: [RecordedTrackPoint]
    let accumulatedRecordedMilliseconds: Int64
    let activeRecordingStartedElapsedRealtimeMilliseconds: Int64?
    let hasStartedRecording: Bool
    let regionMetadata: RecordingRegionMetadata?
    let recordingWarningMessage: String?
    let interruptionReason: RecordingInterruptionReason?
    let interruptionMessage: String?

    init(
        status: RecordingStatus = .idle,
        points: [RecordedTrackPoint] = [],
        accumulatedRecordedMilliseconds: Int64 = 0,
        activeRecordingStartedElapsedRealtimeMilliseconds: Int64? = nil,
        hasStartedRecording: Bool = false,
        regionMetadata: RecordingRegionMetadata? = nil,
        recordingWarningMessage: String? = nil,
        interruptionReason: RecordingInterruptionReason? = nil,
        interruptionMessage: String? = nil
    ) {
        self.status = status
        self.points = points
        self.accumulatedRecordedMilliseconds = max(0, accumulatedRecordedMilliseconds)
        self.activeRecordingStartedElapsedRealtimeMilliseconds = activeRecordingStartedElapsedRealtimeMilliseconds
        self.hasStartedRecording = hasStartedRecording
        self.regionMetadata = regionMetadata
        self.recordingWarningMessage = recordingWarningMessage?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.interruptionReason = interruptionReason
        self.interruptionMessage = interruptionMessage?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    var hasDraft: Bool {
        status != .idle || !points.isEmpty
    }

    var canSave: Bool {
        canSaveRecordedRoute(self)
    }

    var shouldConfirmCancel: Bool {
        shouldConfirmCancelRecording(self)
    }
}

enum RecordingPrimaryAction: Equatable, Sendable {
    case start
    case resume
    case pause
}

@MainActor
@Observable
final class RecordingSessionStore {
    static let shared: RecordingSessionStore = {
        let store = RecordingSessionSnapshotStore()
        let loadedSnapshot = (try? store.loadSnapshot()) ?? nil
        let initialSnapshot = loadedSnapshot.map {
            recoverRecordingSessionSnapshotForCurrentProcess(
                $0,
                nowElapsedRealtimeMilliseconds: Int64(ProcessInfo.processInfo.systemUptime * 1_000)
            )
        } ?? RecordingSessionSnapshot()
        return RecordingSessionStore(
            initialSnapshot: initialSnapshot,
            onSnapshotChange: { snapshot in
                try? store.saveSnapshot(snapshot)
            }
        )
    }()

    private let onSnapshotChange: ((RecordingSessionSnapshot) -> Void)?

    private(set) var snapshot: RecordingSessionSnapshot {
        didSet {
            onSnapshotChange?(snapshot)
        }
    }

    init(
        initialSnapshot: RecordingSessionSnapshot? = nil,
        onSnapshotChange: ((RecordingSessionSnapshot) -> Void)? = nil
    ) {
        self.snapshot = initialSnapshot ?? RecordingSessionSnapshot()
        self.onSnapshotChange = onSnapshotChange
    }

    func currentSnapshot() -> RecordingSessionSnapshot {
        snapshot
    }

    func ensureDraft(regionMetadata: RecordingRegionMetadata?) {
        let resolvedRegion = snapshot.regionMetadata ?? regionMetadata
        switch (snapshot.status, snapshot.points.isEmpty) {
        case (.idle, true):
            replaceSnapshot { snapshot in
                RecordingSessionSnapshot(
                    status: .paused,
                    points: snapshot.points,
                    accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                    activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                    hasStartedRecording: snapshot.hasStartedRecording,
                    regionMetadata: resolvedRegion,
                    recordingWarningMessage: snapshot.recordingWarningMessage,
                    interruptionReason: snapshot.interruptionReason,
                    interruptionMessage: snapshot.interruptionMessage
                )
            }
        default:
            guard snapshot.regionMetadata == nil,
                  let resolvedRegion else {
                return
            }
            replaceSnapshot { snapshot in
                RecordingSessionSnapshot(
                    status: snapshot.status,
                    points: snapshot.points,
                    accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                    activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                    hasStartedRecording: snapshot.hasStartedRecording,
                    regionMetadata: resolvedRegion,
                    recordingWarningMessage: snapshot.recordingWarningMessage,
                    interruptionReason: snapshot.interruptionReason,
                    interruptionMessage: snapshot.interruptionMessage
                )
            }
        }
    }

    func updateRegionMetadata(_ regionMetadata: RecordingRegionMetadata?) {
        guard snapshot.hasDraft else {
            return
        }

        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: snapshot.status,
                points: snapshot.points,
                accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                hasStartedRecording: snapshot.hasStartedRecording,
                regionMetadata: regionMetadata,
                recordingWarningMessage: snapshot.recordingWarningMessage,
                interruptionReason: snapshot.interruptionReason,
                interruptionMessage: snapshot.interruptionMessage
            )
        }
    }

    func start(nowElapsedRealtimeMilliseconds: Int64) {
        activateRecording(nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds)
    }

    func resume(nowElapsedRealtimeMilliseconds: Int64) {
        activateRecording(nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds)
    }

    func pause(
        nowElapsedRealtimeMilliseconds: Int64,
        interruptionReason: RecordingInterruptionReason? = nil,
        interruptionMessage: String? = nil
    ) {
        guard snapshot.status != .idle else {
            return
        }

        let accumulatedRecordedMilliseconds = snapshot.accumulatedRecordedMilliseconds + activeRecordedMilliseconds(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds
        )
        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: .paused,
                points: snapshot.points,
                accumulatedRecordedMilliseconds: accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: nil,
                hasStartedRecording: snapshot.hasStartedRecording,
                regionMetadata: snapshot.regionMetadata,
                recordingWarningMessage: snapshot.recordingWarningMessage,
                interruptionReason: interruptionReason,
                interruptionMessage: interruptionMessage
            )
        }
    }

    func clearDraft() {
        snapshot = RecordingSessionSnapshot()
    }

    func appendPoint(_ point: RecordedTrackPoint) {
        guard snapshot.status == .recording else {
            return
        }

        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: snapshot.status,
                points: snapshot.points + [point],
                accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                hasStartedRecording: snapshot.hasStartedRecording,
                regionMetadata: snapshot.regionMetadata,
                recordingWarningMessage: snapshot.recordingWarningMessage,
                interruptionReason: snapshot.interruptionReason,
                interruptionMessage: snapshot.interruptionMessage
            )
        }
    }

    func setRecordingWarning(_ message: String) {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard snapshot.status == .recording,
              !trimmedMessage.isEmpty,
              snapshot.recordingWarningMessage != trimmedMessage else {
            return
        }

        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: snapshot.status,
                points: snapshot.points,
                accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                hasStartedRecording: snapshot.hasStartedRecording,
                regionMetadata: snapshot.regionMetadata,
                recordingWarningMessage: trimmedMessage,
                interruptionReason: snapshot.interruptionReason,
                interruptionMessage: snapshot.interruptionMessage
            )
        }
    }

    func clearRecordingWarning() {
        guard snapshot.recordingWarningMessage != nil else {
            return
        }

        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: snapshot.status,
                points: snapshot.points,
                accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: snapshot.activeRecordingStartedElapsedRealtimeMilliseconds,
                hasStartedRecording: snapshot.hasStartedRecording,
                regionMetadata: snapshot.regionMetadata,
                recordingWarningMessage: nil,
                interruptionReason: snapshot.interruptionReason,
                interruptionMessage: snapshot.interruptionMessage
            )
        }
    }

    func recordedDurationMilliseconds(nowElapsedRealtimeMilliseconds: Int64) -> Int64 {
        snapshot.accumulatedRecordedMilliseconds + activeRecordedMilliseconds(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds
        )
    }

    func snapshotRoute(
        name: String,
        exportedAtEpochMilliseconds: Int64,
        nowElapsedRealtimeMilliseconds: Int64,
        notes: String = ""
    ) -> RecordedRoute {
        RecordedRoute(
            name: name,
            exportedAtEpochMilliseconds: exportedAtEpochMilliseconds,
            recordedDurationMilliseconds: recordedDurationMilliseconds(
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds
            ),
            points: snapshot.points,
            regionMetadata: snapshot.regionMetadata,
            notes: notes
        )
    }

    private func activateRecording(nowElapsedRealtimeMilliseconds: Int64) {
        guard snapshot.status != .recording else {
            return
        }

        replaceSnapshot { snapshot in
            RecordingSessionSnapshot(
                status: .recording,
                points: snapshot.points,
                accumulatedRecordedMilliseconds: snapshot.accumulatedRecordedMilliseconds,
                activeRecordingStartedElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds,
                hasStartedRecording: true,
                regionMetadata: snapshot.regionMetadata,
                recordingWarningMessage: nil,
                interruptionReason: nil,
                interruptionMessage: nil
            )
        }
    }

    private func activeRecordedMilliseconds(nowElapsedRealtimeMilliseconds: Int64) -> Int64 {
        guard snapshot.status == .recording else {
            return 0
        }
        let activeStart = snapshot.activeRecordingStartedElapsedRealtimeMilliseconds ?? nowElapsedRealtimeMilliseconds
        return max(0, nowElapsedRealtimeMilliseconds - activeStart)
    }

    private func replaceSnapshot(
        _ transform: (RecordingSessionSnapshot) -> RecordingSessionSnapshot
    ) {
        snapshot = transform(snapshot)
    }
}

func canSaveRecordedRoute(_ snapshot: RecordingSessionSnapshot) -> Bool {
    snapshot.status == .paused && !snapshot.points.isEmpty
}

func canConfirmSaveRecordedRoute(
    _ snapshot: RecordingSessionSnapshot,
    requestedFileName: String
) -> Bool {
    !requestedFileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && canSaveRecordedRoute(snapshot)
}

func shouldConfirmCancelRecording(_ snapshot: RecordingSessionSnapshot) -> Bool {
    !snapshot.points.isEmpty
}

func resolveRecordingPrimaryAction(_ snapshot: RecordingSessionSnapshot) -> RecordingPrimaryAction {
    switch snapshot.status {
    case .recording:
        .pause
    case .idle, .paused:
        snapshot.points.isEmpty ? .start : .resume
    }
}

func shouldShowRecordingStatusIndicator(_ snapshot: RecordingSessionSnapshot) -> Bool {
    snapshot.hasStartedRecording
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
