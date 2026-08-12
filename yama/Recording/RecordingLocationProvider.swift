import CoreLocation
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct RecordingLocationManagerConfiguration: Equatable, Sendable {
    let activityType: CLActivityType
    let pausesLocationUpdatesAutomatically: Bool
    let allowsBackgroundLocationUpdates: Bool
    let showsBackgroundLocationIndicator: Bool

    static let activeRouteRecording = RecordingLocationManagerConfiguration(
        activityType: .fitness,
        pausesLocationUpdatesAutomatically: false,
        allowsBackgroundLocationUpdates: true,
        showsBackgroundLocationIndicator: true
    )

    static let inactive = RecordingLocationManagerConfiguration(
        activityType: .other,
        pausesLocationUpdatesAutomatically: true,
        allowsBackgroundLocationUpdates: false,
        showsBackgroundLocationIndicator: false
    )
}

@MainActor
final class MapScreenRecordingLocationProvider: NSObject, RecordingLocationProviding, RecordingCurrentLocationResolving, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private var singleLocationContinuation: CheckedContinuation<MapCurrentLocation?, Never>?
    private var updateSubscription: CLLocationManagerRecordingSubscription?

    var hasLocationPermission = false
    var fallbackLocation: MapCurrentLocation?
    var authorizationStatus: CLAuthorizationStatus {
        locationManager.authorizationStatus
    }

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    func lastKnownLocation() async throws -> MapCurrentLocation? {
        fallbackLocation ?? locationManager.location.map(recordingMapCurrentLocation)
    }

    func resolveCurrentLocation() async throws -> MapCurrentLocation? {
        if let fallbackLocation {
            return fallbackLocation
        }
        return await withCheckedContinuation { continuation in
            singleLocationContinuation = continuation
            locationManager.requestLocation()
        }
    }

    func startRecordingUpdates(
        configuration: RecordingLiveUpdateConfiguration,
        onUpdate: @escaping @MainActor @Sendable ([MapCurrentLocation]) -> Void,
        onAvailabilityChange: @escaping @MainActor @Sendable (Bool) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
    ) throws -> any RecordingLocationSubscription {
        let subscription = CLLocationManagerRecordingSubscription { [weak self] in
            self?.locationManager.stopUpdatingLocation()
            self?.apply(RecordingLocationManagerConfiguration.inactive)
            self?.updateSubscription = nil
        }
        subscription.onUpdate = onUpdate
        subscription.onAvailabilityChange = onAvailabilityChange
        subscription.onFailure = onFailure
        updateSubscription = subscription
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = configuration.minimumDistanceMeters
        apply(.activeRouteRecording)
        locationManager.startUpdatingLocation()
        return subscription
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let resolvedLocations = locations.map(recordingMapCurrentLocation)
        if let continuation = singleLocationContinuation {
            singleLocationContinuation = nil
            continuation.resume(returning: resolvedLocations.last)
        }
        fallbackLocation = resolvedLocations.last ?? fallbackLocation
        updateSubscription?.onAvailabilityChange?(true)
        if !resolvedLocations.isEmpty {
            updateSubscription?.onUpdate?(resolvedLocations)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let coreLocationError = error as? CLError,
           coreLocationError.code == .locationUnknown {
            return
        }
        if let continuation = singleLocationContinuation {
            singleLocationContinuation = nil
            continuation.resume(returning: nil)
        }
        updateSubscription?.onFailure?(error)
    }

    private func apply(_ configuration: RecordingLocationManagerConfiguration) {
        locationManager.activityType = configuration.activityType
        locationManager.pausesLocationUpdatesAutomatically = configuration.pausesLocationUpdatesAutomatically
        locationManager.allowsBackgroundLocationUpdates = configuration.allowsBackgroundLocationUpdates
        if #available(iOS 11.0, *) {
            locationManager.showsBackgroundLocationIndicator = configuration.showsBackgroundLocationIndicator
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        hasLocationPermission = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
    }
}

private final class CLLocationManagerRecordingSubscription: RecordingLocationSubscription {
    let onStop: () -> Void
    var onUpdate: (@MainActor @Sendable ([MapCurrentLocation]) -> Void)?
    var onAvailabilityChange: (@MainActor @Sendable (Bool) -> Void)?
    var onFailure: (@MainActor @Sendable (Error) -> Void)?

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop()
    }
}

func recordingMapCurrentLocation(_ location: CLLocation) -> MapCurrentLocation {
    MapCurrentLocation(location: location, sourceDescription: recordingLocationSourceDescription)
}

private let recordingLocationSourceDescription = "CoreLocation"

enum RecordingDocumentType {
    static let gpx: UTType = UTType(filenameExtension: "gpx") ?? .xml
}

struct RecordingImportDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [RecordingDocumentType.gpx], asCopy: true)
        controller.delegate = context.coordinator
        controller.allowsMultipleSelection = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }
            onPick(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

struct RecordingExportDocumentPicker: UIViewControllerRepresentable {
    let sourceURL: URL
    let onComplete: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forExporting: [sourceURL], asCopy: true)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onComplete: () -> Void
        let onCancel: () -> Void

        init(onComplete: @escaping () -> Void, onCancel: @escaping () -> Void) {
            self.onComplete = onComplete
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onComplete()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
