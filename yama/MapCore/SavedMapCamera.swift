import Foundation

struct SavedMapCamera: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double
    let zoom: Double
    let bearing: Double
    let pitch: Double
}
