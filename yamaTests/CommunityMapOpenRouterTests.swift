import Testing
@testable import yama

@MainActor
struct CommunityMapOpenRouterTests {
    @Test func queueBuffersWhenNoHandlerAttachedAndFlushesLater() {
        let router = CommunityMapOpenRouter()
        let request = sampleRequest(requestToken: 1)

        let message = router.queueMapOpenRequest(request)

        #expect(message == nil)
        #expect(router.hasPendingRequest)

        let handler = StubCommunityMapOpenHandler()
        router.attachHandler(handler)
        let flushMessage = router.flushPendingRequestIfPossible()

        #expect(flushMessage == nil)
        #expect(handler.requests == [request])
        #expect(router.hasPendingRequest == false)
    }

    @Test func queueUsesLiveHandlerAndDoesNotBufferRealErrors() {
        let router = CommunityMapOpenRouter()
        let handler = StubCommunityMapOpenHandler(messageToReturn: "Region for library item not available in app.")
        router.attachHandler(handler)

        let message = router.queueMapOpenRequest(sampleRequest(requestToken: 2))

        #expect(message == "Region for library item not available in app.")
        #expect(handler.requests.map(\.requestToken) == [2])
        #expect(router.hasPendingRequest == false)
    }

    @Test func detachAllowsBufferThenReplayToReplacementHandler() {
        let router = CommunityMapOpenRouter()
        let firstHandler = StubCommunityMapOpenHandler()
        router.attachHandler(firstHandler)
        router.detachHandler(firstHandler)

        let message = router.queueMapOpenRequest(sampleRequest(requestToken: 3))
        #expect(message == nil)
        #expect(router.hasPendingRequest)

        let replacementHandler = StubCommunityMapOpenHandler()
        router.attachHandler(replacementHandler)
        router.flushPendingRequestIfPossible()

        #expect(firstHandler.requests.isEmpty)
        #expect(replacementHandler.requests.map(\.requestToken) == [3])
        #expect(router.hasPendingRequest == false)
    }

    private func sampleRequest(requestToken: Int) -> PendingCommunityMapOpenRequest {
        PendingCommunityMapOpenRequest(
            requestToken: requestToken,
            regionID: "region-42",
            title: "Title",
            notes: "Notes",
            drawings: []
        )
    }
}

@MainActor
private final class StubCommunityMapOpenHandler: CommunityMapOpenHandling {
    var requests: [PendingCommunityMapOpenRequest] = []
    var messageToReturn: String?

    init(messageToReturn: String? = nil) {
        self.messageToReturn = messageToReturn
    }

    func requestCommunityMapOpen(_ request: PendingCommunityMapOpenRequest) -> String? {
        requests.append(request)
        return messageToReturn
    }
}
