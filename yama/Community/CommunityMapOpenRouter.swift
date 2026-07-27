import Foundation

protocol CommunityMapOpenHandling: AnyObject {
    @MainActor func requestCommunityMapOpen(_ request: PendingCommunityMapOpenRequest) -> String?
}

final class CommunityMapOpenRouter {
    private weak var handler: (any CommunityMapOpenHandling)?
    private var pendingRequest: PendingCommunityMapOpenRequest?

    @MainActor
    var hasPendingRequest: Bool {
        pendingRequest != nil
    }

    @MainActor
    func attachHandler(_ handler: any CommunityMapOpenHandling) {
        self.handler = handler
    }

    @MainActor
    func detachHandler(_ handler: any CommunityMapOpenHandling) {
        guard let currentHandler = self.handler,
              ObjectIdentifier(currentHandler) == ObjectIdentifier(handler) else {
            return
        }
        self.handler = nil
    }

    @MainActor
    func queueMapOpenRequest(_ request: PendingCommunityMapOpenRequest) -> String? {
        guard let handler else {
            pendingRequest = request
            return nil
        }
        return handler.requestCommunityMapOpen(request)
    }

    @MainActor
    @discardableResult
    func flushPendingRequestIfPossible() -> String? {
        guard let pendingRequest,
              let handler else {
            return nil
        }
        let message = handler.requestCommunityMapOpen(pendingRequest)
        if message == nil {
            self.pendingRequest = nil
        }
        return message
    }
}
