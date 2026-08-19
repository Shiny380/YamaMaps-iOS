import Testing
@testable import yama

@MainActor
struct RouteRecordingLiveActivityActionTests {
    @Test func handlerRoutesEveryActivityAction() async {
        var received: [RouteRecordingActivityAction] = []
        RouteRecordingLiveActivityActionHandler.handler = { received.append($0) }
        defer { RouteRecordingLiveActivityActionHandler.handler = nil }

        #expect(await RouteRecordingLiveActivityActionHandler.perform(.start))
        #expect(await RouteRecordingLiveActivityActionHandler.perform(.resume))
        #expect(await RouteRecordingLiveActivityActionHandler.perform(.pause))
        #expect(received == [.start, .resume, .pause])
    }

    @Test func unavailableHandlerReportsFailure() async {
        RouteRecordingLiveActivityActionHandler.handler = nil

        let wasHandled = await RouteRecordingLiveActivityActionHandler.perform(.pause)

        #expect(wasHandled == false)
    }
}
