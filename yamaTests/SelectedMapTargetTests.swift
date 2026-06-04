import Testing
@testable import yama

@MainActor
struct SelectedMapTargetTests {
    @Test func onlineTargetTrimsRegionIDAndUsesItAsCanonicalIdentity() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "  alpine-region  "))
        let selectedTarget = SelectedMapTarget.online(target)

        #expect(target.regionID == "alpine-region")
        #expect(selectedTarget.kind == .online)
        #expect(selectedTarget.concreteTargetID == "alpine-region")
        #expect(selectedTarget.canonicalRegionID == "alpine-region")
        #expect(selectedTarget.onlineTarget == target)
        #expect(selectedTarget.offlineTarget == nil)
    }

    @Test func onlineTargetRejectsBlankRegionID() {
        #expect(SelectedOnlineMapTarget(regionID: "   ") == nil)
    }

    @Test func offlineTargetKeepsConcretePackIdentitySeparateFromCanonicalRegionIdentity() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "  pack-42  ",
                sourceRegionID: "  alpine-region  "
            )
        )
        let selectedTarget = SelectedMapTarget.offline(target)

        #expect(target.offlineRegionID == "pack-42")
        #expect(target.sourceRegionID == "alpine-region")
        #expect(selectedTarget.kind == .offline)
        #expect(selectedTarget.concreteTargetID == "pack-42")
        #expect(selectedTarget.canonicalRegionID == "alpine-region")
        #expect(selectedTarget.onlineTarget == nil)
        #expect(selectedTarget.offlineTarget == target)
    }

    @Test func offlineTargetNormalizesBlankSourceRegionIDToNil() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "   "
            )
        )

        #expect(target.sourceRegionID == nil)
        #expect(SelectedMapTarget.offline(target).canonicalRegionID == nil)
    }

    @Test func offlineTargetRejectsBlankConcretePackIdentity() {
        #expect(SelectedOfflineMapTarget(offlineRegionID: "", sourceRegionID: "alpine-region") == nil)
    }
}
