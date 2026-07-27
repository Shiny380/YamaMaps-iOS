import Foundation

@MainActor
final class UnauthorizedNotifier {
    typealias Listener = () -> Void
    typealias SignalListener = (AuthSignal) -> Void

    private var listeners: [UUID: Listener] = [:]
    private var signalListeners: [UUID: SignalListener] = [:]

    @discardableResult
    func addListener(_ listener: @escaping Listener) -> UUID {
        let id = UUID()
        listeners[id] = listener
        return id
    }

    @discardableResult
    func addSignalListener(_ listener: @escaping SignalListener) -> UUID {
        let id = UUID()
        signalListeners[id] = listener
        return id
    }

    func removeListener(_ id: UUID) {
        listeners.removeValue(forKey: id)
        signalListeners.removeValue(forKey: id)
    }

    func notifyUnauthorized() {
        emit(.unauthorized)
    }

    func emit(_ signal: AuthSignal) {
        if signal == .unauthorized {
            listeners.values.forEach { $0() }
        }
        signalListeners.values.forEach { $0(signal) }
    }
}
