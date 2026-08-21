import CoreMotion
import Foundation

struct RecordingBarometricAltitudeSample: Equatable, Sendable {
    let relativeAltitudeMeters: Double
    let timestampUptimeSeconds: TimeInterval

    init(relativeAltitudeMeters: Double, timestampUptimeSeconds: TimeInterval) {
        self.relativeAltitudeMeters = relativeAltitudeMeters
        self.timestampUptimeSeconds = timestampUptimeSeconds
    }
}

@MainActor
protocol RecordingBarometricAltitudeSubscription: AnyObject {
    func stop()
}

@MainActor
protocol RecordingBarometricAltitudeProviding: AnyObject {
    func startUpdates(
        onUpdate: @escaping @MainActor @Sendable (RecordingBarometricAltitudeSample) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
    ) throws -> any RecordingBarometricAltitudeSubscription
}

enum RecordingBarometricAltitudeProviderError: Error {
    case unavailable
}

@MainActor
final class CoreMotionRecordingBarometricAltitudeProvider: RecordingBarometricAltitudeProviding {
    private let altimeter = CMAltimeter()
    private var onUpdate: (@MainActor @Sendable (RecordingBarometricAltitudeSample) -> Void)?
    private var onFailure: (@MainActor @Sendable (Error) -> Void)?
    private var generation = 0

    func startUpdates(
        onUpdate: @escaping @MainActor @Sendable (RecordingBarometricAltitudeSample) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
    ) throws -> any RecordingBarometricAltitudeSubscription {
        guard CMAltimeter.isRelativeAltitudeAvailable() else {
            throw RecordingBarometricAltitudeProviderError.unavailable
        }

        stopUpdates()
        generation += 1
        let generation = generation
        self.onUpdate = onUpdate
        self.onFailure = onFailure
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] altitudeData, error in
            if let error {
                Task { @MainActor [weak self] in
                    guard self?.generation == generation else {
                        return
                    }
                    self?.onFailure?(error)
                }
                return
            }
            guard let altitudeData,
                  altitudeData.relativeAltitude.doubleValue.isFinite,
                  altitudeData.timestamp.isFinite else {
                return
            }
            Task { @MainActor [weak self] in
                guard self?.generation == generation else {
                    return
                }
                self?.onUpdate?(
                    RecordingBarometricAltitudeSample(
                        relativeAltitudeMeters: altitudeData.relativeAltitude.doubleValue,
                        timestampUptimeSeconds: altitudeData.timestamp
                    )
                )
            }
        }
        return CoreMotionRecordingBarometricAltitudeSubscription { [weak self] in
            self?.stopUpdates(generation: generation)
        }
    }

    private func stopUpdates(generation: Int? = nil) {
        guard generation == nil || generation == self.generation else {
            return
        }
        self.generation += 1
        altimeter.stopRelativeAltitudeUpdates()
        onUpdate = nil
        onFailure = nil
    }
}

@MainActor
private final class CoreMotionRecordingBarometricAltitudeSubscription: RecordingBarometricAltitudeSubscription {
    private var onStop: (() -> Void)?

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop?()
        onStop = nil
    }
}
