import Foundation

struct MapStyle: Equatable, Sendable, Codable {
    let id: String
    let label: String

    init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}
