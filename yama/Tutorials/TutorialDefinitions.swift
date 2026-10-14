enum TutorialDefinitions {
    static let mainMenuBasics = TutorialDefinition(
        id: .mainMenuBasics,
        route: .mainMenu,
        steps: [
            TutorialStep(
                target: nil,
                title: "Welcome to Yama Maps",
                body: "山",
                placement: .below,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mainMenuRegionsList,
                title: "Yama Maps Regions",
                body: "Our high detail custom curated maps for smaller regions.",
                placement: .topTrailing,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mainMenuRegionsList,
                title: "Mapbox Regions",
                body: "These are the standard maps for larger regions.",
                placement: .bottomTrailing,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mainMenuCommunityTab,
                title: "Community Data",
                body: "See what plans and guides have been created and contribute your own.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            )
        ]
    )

    static let mapBasics = TutorialDefinition(
        id: .mapBasics,
        route: .map,
        steps: [
            TutorialStep(
                target: .mapBearingBox,
                title: "Bearing Box",
                body: "See your bearing.\nTap bearing to expand and continue.",
                placement: .below,
                allowsTargetTap: true,
                advancesOnTargetTap: true
            ),
            TutorialStep(
                target: .mapBearingBox,
                title: "Bearing Box",
                body: "Tap coordinates to copy.",
                placement: .below,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mapActionDockMenuButton,
                title: "Menu",
                body: "Tap to open menu and continue.",
                placement: .leading,
                allowsTargetTap: true,
                advancesOnTargetTap: true
            ),
            TutorialStep(
                target: .mapActionDockModes,
                title: "Modes",
                body: "Enter planning or recording mode.",
                placement: .leading,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mapActionDockViews,
                title: "View",
                body: "View existing recordings and plans.",
                placement: .leading,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            )
        ]
    )

    static let planningBasics = TutorialDefinition(
        id: .planningBasics,
        route: .planning,
        steps: [
            TutorialStep(
                target: .drawingPalette,
                title: "Planning Mode",
                body: "Quick tutorial.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .drawingToolRow,
                title: "Tools",
                body: "Select a tool or shape.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .drawingLineTool,
                title: "Line Tool",
                body: "Tap to add points.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .drawingLineTool,
                title: "Line Tool Freehand",
                body: "Hold end point or initial point to enter freehand mode.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .drawingInfoButton,
                title: "Info",
                body: "Add info and manage syncing, sharing and publishing.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .drawingPickerButton,
                title: "Picker",
                body: "Open, import, or export plans; create a new plan.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            ),
            TutorialStep(
                target: .mapCanvas,
                title: "Go Share!",
                body: "Mark up the map and share with friends or community.",
                placement: .above,
                allowsTargetTap: false,
                advancesOnTargetTap: false
            )
        ]
    )

    static func definition(for id: TutorialID) -> TutorialDefinition {
        switch id {
        case .mainMenuBasics:
            mainMenuBasics
        case .mapBasics:
            mapBasics
        case .planningBasics:
            planningBasics
        }
    }
}
