import CoreGraphics
import Testing
@testable import yama

@MainActor
struct MapChromeLayoutTests {
    @Test func bearingBoxLayoutMatchesCurrentSizingConstants() {
        #expect(MapChromeLayout.bearingBoxMinWidth == CGFloat(150))
        #expect(MapChromeLayout.bearingBoxHorizontalPadding == CGFloat(8))
        #expect(MapChromeLayout.bearingBoxVerticalPadding == CGFloat(6))
        #expect(MapChromeLayout.bearingBoxExpandedVerticalPadding == CGFloat(8))
        #expect(MapChromeLayout.bearingBoxExpandedSectionSpacing == CGFloat(10))
        #expect(MapChromeLayout.bearingBoxExpandedLineSpacing == CGFloat(9))
        #expect(MapChromeLayout.bearingBoxCornerRadius == CGFloat(20))
    }

    @Test func dockLayoutMatchesAndroidButtonConstants() {
        #expect(MapChromeLayout.dockVerticalSpacing == CGFloat(8))
        #expect(MapChromeLayout.actionButtonWidth == CGFloat(180))
        #expect(MapChromeLayout.actionButtonHeight == CGFloat(44))
        #expect(MapChromeLayout.utilityButtonSize == CGFloat(40))
        #expect(MapChromeLayout.menuButtonSize == CGFloat(56))
    }

    @Test func actionDockPresentationKeepsAndroidUtilityOrder() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            isLineTrackingActive: true
        )

        let state = MapActionDockPresentationState(input: input)

        #expect(state.utilityKinds == [.stopLineTracking, .overlayVisibility, .layers, .location])
    }

    @Test func dockRowButtonsUseSecondaryBackgroundAndDisabledAlpha() {
        let enabledStyle = resolveMapActionDockRowButtonStyle(isEnabled: true)
        let disabledStyle = resolveMapActionDockRowButtonStyle(isEnabled: false)

        #expect(enabledStyle.backgroundRole == .secondaryBackground)
        #expect(enabledStyle.foregroundRole == .foreground)
        #expect(enabledStyle.foregroundOpacity == 1)
        #expect(disabledStyle.backgroundRole == .secondaryBackground)
        #expect(disabledStyle.foregroundRole == .foreground)
        #expect(disabledStyle.foregroundOpacity == MapChromeStyle.disabledForegroundAlpha)
    }

    @Test func stopTrackingUtilityUsesPrimaryParityStyle() {
        let style = resolveMapActionDockUtilityButtonStyle(
            kind: .stopLineTracking,
            overlayVisible: true,
            followMode: .tracking
        )

        #expect(style.backgroundRole == .accentBackground)
        #expect(style.foregroundRole == .whiteForeground)
        #expect(style.foregroundOpacity == 1)
    }

    @Test func locationUtilityStyleChangesWithFollowMode() {
        let idleStyle = resolveMapActionDockUtilityButtonStyle(
            kind: .location,
            overlayVisible: true,
            followMode: .none
        )
        let trackingStyle = resolveMapActionDockUtilityButtonStyle(
            kind: .location,
            overlayVisible: true,
            followMode: .tracking
        )

        #expect(idleStyle.backgroundRole == .secondaryBackground)
        #expect(idleStyle.foregroundRole == .foreground)
        #expect(idleStyle.foregroundOpacity == MapChromeStyle.disabledForegroundAlpha)
        #expect(trackingStyle.backgroundRole == .accentBackground)
        #expect(trackingStyle.foregroundRole == .whiteForeground)
        #expect(trackingStyle.foregroundOpacity == 1)
    }

    @Test func bearingBoxUsesLightSurfaceParityStyle() {
        let style = resolveMapBearingBoxStyle()

        #expect(style.backgroundRole == .background)
        #expect(style.foregroundRole == .foreground)
        #expect(style.backgroundOpacity == 1)
    }

    @Test func mapBackButtonUsesOppositeBottomCornerForRightDock() {
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomRight,
                activityState: .default,
                isActionDockExpanded: false,
                showsActionArea: true,
                hasWideActionAccessory: true
            ) == .bottomLeading
        )
    }

    @Test func mapBackButtonFollowsLeftDockWhenCompactAccessoryFits() {
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomLeft,
                activityState: .default,
                isActionDockExpanded: false,
                showsActionArea: true,
                hasWideActionAccessory: false
            ) == .afterActionArea
        )
    }

    @Test func mapBackButtonHidesBesideWideLeftDockAccessory() {
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomLeft,
                activityState: .default,
                isActionDockExpanded: false,
                showsActionArea: true,
                hasWideActionAccessory: true
            ) == .hidden
        )
    }

    @Test func mapBackButtonHidesForActivePalettesAndExpandedMenu() {
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomRight,
                activityState: .draw,
                isActionDockExpanded: false,
                showsActionArea: true,
                hasWideActionAccessory: false
            ) == .hidden
        )
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomRight,
                activityState: .record,
                isActionDockExpanded: false,
                showsActionArea: true,
                hasWideActionAccessory: false
            ) == .hidden
        )
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomRight,
                activityState: .default,
                isActionDockExpanded: true,
                showsActionArea: true,
                hasWideActionAccessory: false
            ) == .hidden
        )
    }

    @Test func mapBackButtonRemainsAvailableWithoutSelectedMap() {
        #expect(
            resolveMapBackButtonPlacement(
                actionDockSide: .bottomLeft,
                activityState: .default,
                isActionDockExpanded: false,
                showsActionArea: false,
                hasWideActionAccessory: false
            ) == .bottomLeading
        )
    }
}
