import SwiftUI

extension MapActionDockSide {
    var actionAreaAlignment: Alignment {
        switch self {
        case .bottomLeft:
            .bottomLeading
        case .bottomRight:
            .bottomTrailing
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .bottomLeft:
            .leading
        case .bottomRight:
            .trailing
        }
    }
}

struct MapSceneChromePlacementState: Equatable, Sendable {
    let actionDockSide: MapActionDockSide
    let showsConnectionBanner: Bool
    let showsBearingBox: Bool
    let showsActionArea: Bool
    let showsMapboxLogo: Bool
    let topChromePadding: CGFloat

    init(
        input: MapSceneInput,
        containerState: MapSceneContainerState
    ) {
        self.actionDockSide = input.uiState.actionDockSide
        self.showsConnectionBanner = containerState.showsConnectionBanner
        self.showsBearingBox = input.selectedTarget != nil
        self.showsActionArea = input.selectedTarget != nil && input.uiState.activityState != .createRegion
        self.showsMapboxLogo = containerState.showsMapboxLogo
        self.topChromePadding = containerState.showsConnectionBanner
            ? MapChromeLayout.topChromePaddingWithBanner
            : MapChromeLayout.topChromePadding
    }
}

struct MapSceneCenterCrosshairView: View {
    var body: some View {
        ZStack {
            crossArm(width: 18, height: 2)
            crossArm(width: 2, height: 18)
        }
        .foregroundStyle(Color.black.opacity(0.88))
        .accessibilityHidden(true)
    }

    private func crossArm(width: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(Color.black.opacity(0.88))
            .frame(width: width, height: height)
    }
}

