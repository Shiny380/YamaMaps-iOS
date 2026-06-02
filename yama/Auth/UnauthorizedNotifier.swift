import Foundation

@MainActor
final class UnauthorizedNotifier {
    typealias Listener = () -> Void

    private var listeners: [UUID: Listener] = [:]

    @discardableResult
    func addListener(_ listener: @escaping Listener) -> UUID {
        let id = UUID()
        listeners[id] = listener
        return id
    }

    func removeListener(_ id: UUID) {
        listeners.removeValue(forKey: id)
    }

    func notifyUnauthorized() {
        listeners.values.forEach { $0() }
    }
}
