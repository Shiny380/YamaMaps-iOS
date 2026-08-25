import Foundation

enum TutorialID: String, CaseIterable, Codable, Hashable, Sendable {
    case mainMenuBasics
    case mapBasics
    case planningBasics
}

enum TutorialTargetID: Hashable, Sendable {
    case mainMenuRegionsList
    case mainMenuCommunityTab
    case mapBearingBox
    case mapActionDockMenuButton
    case mapActionDockModes
    case mapActionDockViews
    case drawingPalette
    case drawingToolRow
    case drawingLineTool
    case drawingInfoButton
    case drawingPickerButton
    case mapCanvas
}

enum TutorialRoute: Hashable, Sendable {
    case mainMenu
    case map
    case planning
}

enum TutorialCardPlacement: Equatable, Sendable {
    case above
    case below
    case leading
    case trailing
    case topTrailing
    case bottomTrailing
    case automatic
}

struct TutorialStep: Equatable, Sendable {
    let target: TutorialTargetID?
    let title: String
    let body: String
    let placement: TutorialCardPlacement
    let allowsTargetTap: Bool
    let advancesOnTargetTap: Bool
}

struct TutorialDefinition: Equatable, Sendable {
    let id: TutorialID
    let route: TutorialRoute
    let steps: [TutorialStep]
}

func shouldShowTutorialNextButton(for step: TutorialStep) -> Bool {
    !step.advancesOnTargetTap
}
