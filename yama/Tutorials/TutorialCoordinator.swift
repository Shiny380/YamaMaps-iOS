import Observation

@MainActor
@Observable
final class TutorialCoordinator {
    private let progressStore: TutorialProgressStore
    private let userID: String

    private(set) var activeTutorial: TutorialDefinition?
    private(set) var currentStepIndex = 0

    init(userID: String, progressStore: TutorialProgressStore) {
        self.userID = userID
        self.progressStore = progressStore
    }

    var currentStep: TutorialStep? {
        guard let activeTutorial, activeTutorial.steps.indices.contains(currentStepIndex) else {
            return nil
        }
        return activeTutorial.steps[currentStepIndex]
    }

    var canGoBack: Bool {
        currentStepIndex > 0
    }

    func startIfEligible(_ tutorial: TutorialDefinition, route: TutorialRoute) {
        guard activeTutorial == nil,
              tutorial.route == route,
              !tutorial.steps.isEmpty,
              !progressStore.hasCompleted(tutorial.id, userID: userID) else {
            return
        }

        activeTutorial = tutorial
        currentStepIndex = 0
    }

    func next() {
        guard let activeTutorial else {
            return
        }

        if currentStepIndex == activeTutorial.steps.count - 1 {
            complete()
        } else {
            currentStepIndex += 1
        }
    }

    func back() {
        guard currentStepIndex > 0 else {
            return
        }
        currentStepIndex -= 1
    }

    func advanceIfActiveTargetTapped(_ targetID: TutorialTargetID) {
        guard let currentStep,
              currentStep.advancesOnTargetTap,
              currentStep.target == .some(targetID) else {
            return
        }
        next()
    }

    func complete() {
        guard let activeTutorial else {
            return
        }

        progressStore.markCompleted(activeTutorial.id, userID: userID)
        self.activeTutorial = nil
        currentStepIndex = 0
    }

    func reset(_ tutorialID: TutorialID) {
        progressStore.reset(tutorialID, userID: userID)
        if activeTutorial?.id == tutorialID {
            activeTutorial = nil
            currentStepIndex = 0
        }
    }

    func dismissForRouteChange() {
        activeTutorial = nil
        currentStepIndex = 0
    }
}
