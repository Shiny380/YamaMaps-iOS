import Testing
@testable import yama

@MainActor
struct TutorialCoordinatorTests {
    @Test func startsOnlyForMatchingRouteAndIncompleteTutorial() {
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: TutorialCoordinatorStorage())
        )

        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)

        #expect(coordinator.activeTutorial?.id == .mapBasics)
        #expect(coordinator.currentStepIndex == 0)
        #expect(coordinator.currentStep?.target == .mapBearingBox)
    }

    @Test func untargetedStepStartsAndRequiresNext() {
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: TutorialCoordinatorStorage())
        )
        coordinator.startIfEligible(TutorialDefinitions.mainMenuBasics, route: .mainMenu)

        #expect(coordinator.currentStep?.target == nil)
        coordinator.advanceIfActiveTargetTapped(.mapBearingBox)
        #expect(coordinator.currentStepIndex == 0)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 1)
    }

    @Test func ignoresTutorialWhenRouteDoesNotMatch() {
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: TutorialCoordinatorStorage())
        )

        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .mainMenu)

        #expect(coordinator.activeTutorial?.id == nil)
    }

    @Test func startingAnActiveTutorialPreservesCurrentStep() {
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: TutorialCoordinatorStorage())
        )
        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)
        coordinator.next()

        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)

        #expect(coordinator.currentStepIndex == 1)
    }

    @Test func targetTapAdvancesOnlyOptedInCurrentStep() {
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: TutorialCoordinatorStorage())
        )
        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)

        coordinator.advanceIfActiveTargetTapped(.mapActionDockMenuButton)
        #expect(coordinator.currentStepIndex == 0)

        coordinator.advanceIfActiveTargetTapped(.mapBearingBox)
        #expect(coordinator.currentStepIndex == 1)

        coordinator.advanceIfActiveTargetTapped(.mapBearingBox)
        #expect(coordinator.currentStepIndex == 1)

        coordinator.next()
        coordinator.advanceIfActiveTargetTapped(.mapActionDockMenuButton)
        #expect(coordinator.currentStepIndex == 3)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 4)

        coordinator.next()
        #expect(coordinator.activeTutorial?.id == nil)
    }

    @Test func nextBackAndDoneManageTutorialLifecycle() {
        let storage = TutorialCoordinatorStorage()
        let coordinator = TutorialCoordinator(
            userID: "user-1",
            progressStore: TutorialProgressStore(storage: storage)
        )
        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)

        coordinator.back()
        #expect(coordinator.currentStepIndex == 0)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 1)
        #expect(coordinator.canGoBack)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 2)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 3)

        coordinator.next()
        #expect(coordinator.currentStepIndex == 4)

        coordinator.next()
        #expect(coordinator.activeTutorial?.id == nil)
        #expect(storage.values["tutorial_completed_mapBasics_user-1"] as? Bool == true)
    }

    @Test func resetMakesCompletedTutorialEligibleAgain() {
        let storage = TutorialCoordinatorStorage()
        let progress = TutorialProgressStore(storage: storage)
        let coordinator = TutorialCoordinator(userID: "user-1", progressStore: progress)
        progress.markCompleted(.mapBasics, userID: "user-1")

        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)
        #expect(coordinator.activeTutorial?.id == nil)

        coordinator.reset(.mapBasics)
        coordinator.startIfEligible(TutorialDefinitions.mapBasics, route: .map)

        #expect(coordinator.activeTutorial?.id == .mapBasics)
    }
}

private final class TutorialCoordinatorStorage: TutorialKeyValueStoring {
    var values: [String: Any] = [:]

    func object(forKey defaultName: String) -> Any? {
        values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    func removeObject(forKey defaultName: String) {
        values.removeValue(forKey: defaultName)
    }
}
