import Foundation

struct MapFollowModeCycleResult: Equatable, Sendable {
    let nextFollowMode: MapFollowMode
    let camera: SavedMapCamera?

    init(nextFollowMode: MapFollowMode, camera: SavedMapCamera?) {
        self.nextFollowMode = nextFollowMode
        self.camera = camera
    }
}

enum MapFollowModeCyclePolicy {
    static func resolveNextState(
        followMode: MapFollowMode,
        currentCamera: SavedMapCamera?,
        currentLocation: MapCurrentLocation
    ) -> MapFollowModeCycleResult {
        switch followMode {
        case .none:
            return MapFollowModeCycleResult(
                nextFollowMode: .tracking,
                camera: currentCamera?.recentered(on: currentLocation)
            )
        case .tracking:
            return MapFollowModeCycleResult(
                nextFollowMode: .trackingCompass,
                camera: nil
            )
        case .trackingCompass:
            return MapFollowModeCycleResult(
                nextFollowMode: .none,
                camera: currentCamera?.recentered(on: currentLocation, bearing: 0)
            )
        }
    }
}
