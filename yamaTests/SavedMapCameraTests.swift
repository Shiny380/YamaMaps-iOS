import Testing
@testable import yama

struct SavedMapCameraTests {
    @Test func clampedCenterKeepsCameraInsideBounds() {
        let camera = SavedMapCamera(latitude: 3, longitude: -2, zoom: 10, bearing: 45, pitch: 20)
        let bounds = RegionBounds(north: 2, east: 1, south: 0, west: -1)

        #expect(camera.clampedCenter(to: bounds) == SavedMapCamera(
            latitude: 2,
            longitude: -1,
            zoom: 10,
            bearing: 45,
            pitch: 20
        ))
    }

    @Test func clampedCenterLeavesInBoundsCameraUnchanged() {
        let camera = SavedMapCamera(latitude: 1, longitude: 0, zoom: 8, bearing: 0, pitch: 0)
        let bounds = RegionBounds(north: 2, east: 1, south: 0, west: -1)

        #expect(camera.clampedCenter(to: bounds) == camera)
    }
}
