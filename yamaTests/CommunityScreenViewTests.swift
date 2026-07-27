import Testing
@testable import yama

struct CommunityScreenViewTests {
    @Test func communityPlanRowMenuActionsMatchAndroidParityWhenSaveAllowed() {
        #expect(communityPlanRowMenuActions(canSaveToLocal: true) == [.report, .saveLocalCopy, .info])
    }

    @Test func communityPlanRowMenuActionsCollapseToInfoOnlyWhenOwned() {
        #expect(communityPlanRowMenuActions(canSaveToLocal: false) == [.info])
    }
}
