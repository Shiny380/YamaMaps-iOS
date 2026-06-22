import Foundation

enum DrawingShapeEditingSupport {
    static func initialShapeRotationDegrees(mapBearingDegrees: Double) -> Double {
        let invertedBearing = -mapBearingDegrees
        let normalized = invertedBearing.truncatingRemainder(dividingBy: 360.0)
        return normalized < 0 ? normalized + 360.0 : normalized
    }
}
