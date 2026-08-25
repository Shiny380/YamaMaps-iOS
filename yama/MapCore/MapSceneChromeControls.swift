import SwiftUI
import UIKit

enum MapChromeStyle {
    static let background = AppTheme.chromeOverlayBackground
    static let secondaryBackground = AppTheme.chromeSecondary
    static let foreground = AppTheme.chromePrimary
    static let accentBackground = Color.accentColor
    static let whiteForeground = Color.white
    static let disabledForegroundAlpha = 0.45
}

enum MapChromeLayout {
    static let bearingBoxMinWidth: CGFloat = 150
    static let bearingBoxHorizontalPadding: CGFloat = 8
    static let bearingBoxVerticalPadding: CGFloat = 6
    static let bearingBoxExpandedVerticalPadding: CGFloat = 8
    static let bearingBoxExpandedSectionSpacing: CGFloat = 10
    static let bearingBoxExpandedLineSpacing: CGFloat = 9
    static let bearingBoxCornerRadius: CGFloat = 20
    static let dockVerticalSpacing: CGFloat = 8
    static let actionButtonWidth: CGFloat = 180
    static let actionButtonHeight: CGFloat = 44
    static let utilityButtonSize: CGFloat = 40
    static let menuButtonSize: CGFloat = 56
    static let statusChipSize: CGFloat = 38
    static let topChromePadding: CGFloat = 8
}

enum MapChromeColorRole: Equatable {
    case background
    case secondaryBackground
    case accentBackground
    case foreground
    case whiteForeground
}

struct MapChromeButtonStyleState: Equatable {
    let backgroundRole: MapChromeColorRole
    let foregroundRole: MapChromeColorRole
    let backgroundOpacity: Double
    let foregroundOpacity: Double
}

func resolveMapActionDockMenuButtonStyle() -> MapChromeButtonStyleState {
    MapChromeButtonStyleState(
        backgroundRole: .secondaryBackground,
        foregroundRole: .foreground,
        backgroundOpacity: 1,
        foregroundOpacity: 1
    )
}

func resolveMapActionDockRowButtonStyle(isEnabled: Bool) -> MapChromeButtonStyleState {
    MapChromeButtonStyleState(
        backgroundRole: .secondaryBackground,
        foregroundRole: .foreground,
        backgroundOpacity: 1,
        foregroundOpacity: isEnabled ? 1 : MapChromeStyle.disabledForegroundAlpha
    )
}

func resolveMapActionDockUtilityButtonStyle(
    kind: MapActionDockUtilityKind,
    overlayVisible: Bool,
    followMode: MapFollowMode
) -> MapChromeButtonStyleState {
    switch kind {
    case .stopLineTracking:
        return MapChromeButtonStyleState(
            backgroundRole: .accentBackground,
            foregroundRole: .whiteForeground,
            backgroundOpacity: 1,
            foregroundOpacity: 1
        )
    case .layers:
        return MapChromeButtonStyleState(
            backgroundRole: .secondaryBackground,
            foregroundRole: .foreground,
            backgroundOpacity: 1,
            foregroundOpacity: 1
        )
    case .overlayVisibility:
        return MapChromeButtonStyleState(
            backgroundRole: .secondaryBackground,
            foregroundRole: .foreground,
            backgroundOpacity: 1,
            foregroundOpacity: overlayVisible ? 1 : MapChromeStyle.disabledForegroundAlpha
        )
    case .location:
        if followMode == .none {
            return MapChromeButtonStyleState(
                backgroundRole: .secondaryBackground,
                foregroundRole: .foreground,
                backgroundOpacity: 1,
                foregroundOpacity: MapChromeStyle.disabledForegroundAlpha
            )
        }
        return MapChromeButtonStyleState(
            backgroundRole: .accentBackground,
            foregroundRole: .whiteForeground,
            backgroundOpacity: 1,
            foregroundOpacity: 1
        )
    }
}

func resolveMapBearingBoxStyle() -> MapChromeButtonStyleState {
    MapChromeButtonStyleState(
        backgroundRole: .background,
        foregroundRole: .foreground,
        backgroundOpacity: 1,
        foregroundOpacity: 1
    )
}

func chromeColor(for role: MapChromeColorRole) -> Color {
    switch role {
    case .background:
        MapChromeStyle.background
    case .secondaryBackground:
        MapChromeStyle.secondaryBackground
    case .accentBackground:
        MapChromeStyle.accentBackground
    case .foreground:
        MapChromeStyle.foreground
    case .whiteForeground:
        MapChromeStyle.whiteForeground
    }
}

struct MapBearingBoxPresentationState: Equatable, Sendable {
    let headingLine: String
    let currentCanvasName: String?
    let lineTrackingDisplay: String?
    let isExpanded: Bool
    let mapLine: MapBearingBoxLine
    let mapElevationLine: String
    let locationLine: MapBearingBoxLine
    let locationAccuracy: String?
    let locationElevationLine: String

    init(input: MapSceneInput, isExpandedOverride: Bool? = nil) {
        let bearingBoxState = isExpandedOverride == nil
            ? input.bearingBoxState
            : MapBearingBoxState(
                isExpanded: isExpandedOverride ?? input.bearingBoxState.isExpanded,
                compassHeadingDegrees: input.bearingBoxState.compassHeadingDegrees,
                camera: input.bearingBoxState.camera,
                mapElevationMeters: input.bearingBoxState.mapElevationMeters
            )
        let content = MapBearingBoxContentProvider.content(
            bearingBoxState: bearingBoxState,
            locationState: input.locationState
        )
        self.headingLine = content.headingLine
        self.currentCanvasName = input.uiState.isDrawingCanvasVisible
            ? (input.currentCanvasName ?? (input.uiState.activityState == .draw ? "New / unsaved canvas" : nil))
            : nil
        self.lineTrackingDisplay = input.lineTrackingDisplay
        self.isExpanded = bearingBoxState.isExpanded
        self.mapLine = content.mapLine
        self.mapElevationLine = content.mapElevationLine
        self.locationLine = content.locationLine
        self.locationAccuracy = content.locationAccuracy
        self.locationElevationLine = content.locationElevationLine
    }
}

enum MapActionDockUtilityKind: String, Equatable, Sendable {
    case stopLineTracking
    case overlayVisibility
    case layers
    case location
}

enum MapActionDockItemAction: Equatable, Sendable {
    case mainMenu
    case plans
    case recordings
    case record
    case plan
    case collabPlan
    case downloadRegion
}

struct MapActionDockItem: Equatable, Sendable {
    let title: String
    let systemImageName: String
    let isEnabled: Bool
    let action: MapActionDockItemAction?
}

struct MapActionDockPresentationState: Equatable, Sendable {
    let isExpanded: Bool
    let side: MapActionDockSide
    let menuItems: [MapActionDockItem]
    let toolItems: [MapActionDockItem]
    let utilityKinds: [MapActionDockUtilityKind]
    let overlayVisible: Bool
    let followMode: MapFollowMode

    init(
        input: MapSceneInput,
        isExpandedOverride: Bool? = nil,
        overlayVisibleOverride: Bool? = nil,
        lineTrackingActiveOverride: Bool? = nil
    ) {
        self.isExpanded = isExpandedOverride ?? input.isActionDockExpanded
        self.side = input.uiState.actionDockSide
        let hasActiveRegion = input.selectedTarget != nil
        let canDownloadRegion = input.selectedTarget?.kind == .online

        self.menuItems = [
            MapActionDockItem(title: "Main menu", systemImageName: "list.bullet", isEnabled: true, action: .mainMenu),
            MapActionDockItem(title: "Plans", systemImageName: "folder", isEnabled: hasActiveRegion, action: .plans),
            MapActionDockItem(title: "Activities", systemImageName: "record.circle", isEnabled: hasActiveRegion, action: .recordings)
        ]
        self.toolItems = [
            MapActionDockItem(title: "Record", systemImageName: "record.circle", isEnabled: hasActiveRegion, action: .record),
            MapActionDockItem(title: "Plan", systemImageName: "pencil", isEnabled: hasActiveRegion, action: .plan),
            MapActionDockItem(title: "Collab Plan", systemImageName: "pencil.and.scribble", isEnabled: hasActiveRegion, action: .collabPlan),
            MapActionDockItem(title: "Download region", systemImageName: "arrow.down.circle", isEnabled: canDownloadRegion, action: .downloadRegion)
        ]
        let isLineTrackingActive = lineTrackingActiveOverride ?? input.isLineTrackingActive
        self.utilityKinds = isLineTrackingActive
            ? [.stopLineTracking, .overlayVisibility, .layers, .location]
            : [.overlayVisibility, .layers, .location]
        self.overlayVisible = overlayVisibleOverride ?? (
            input.uiState.isDrawingCanvasVisible ||
                (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
        )
        self.followMode = input.locationState.followMode
    }
}

struct MapSceneChromeStatusState: Equatable, Sendable {
    let showsRecordingChip: Bool
    let isRecordingPaused: Bool
    let showsFreehandChip: Bool

    init(input: MapSceneInput) {
        self.showsRecordingChip = input.isRecordingStarted
        self.isRecordingPaused = input.isRecordingPaused
        self.showsFreehandChip = input.isFreehandActive
    }
}

func resolveNextOverlayVisibility(
    isDrawingCanvasVisible: Bool,
    hasDisplayedRoute: Bool,
    isDisplayedRouteVisible: Bool
) -> Bool {
    !(isDrawingCanvasVisible || (hasDisplayedRoute && isDisplayedRouteVisible))
}

struct MapSceneBearingBoxView: View {
    let state: MapBearingBoxPresentationState
    let onExpandedChange: () -> Void
    let onToast: (String) -> Void
    @State private var copyFeedbackID = 0

    var body: some View {
        let style = resolveMapBearingBoxStyle()

        return VStack(alignment: .leading, spacing: state.isExpanded ? MapChromeLayout.bearingBoxExpandedSectionSpacing : 2) {
            Button(action: onExpandedChange) {
                ZStack {
                    Text(state.headingLine)
                        .font(.caption)
                        .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                        .frame(maxWidth: .infinity, alignment: .center)

                    HStack {
                        Spacer(minLength: 0)
                        Image(systemName: state.isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                    }
                }
                .frame(minWidth: MapChromeLayout.bearingBoxMinWidth)
            }
            .buttonStyle(.plain)

            if let currentCanvasName = state.currentCanvasName {
                Text(currentCanvasName)
                    .font(.caption)
                    .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if let lineTrackingDisplay = state.lineTrackingDisplay {
                Text(lineTrackingDisplay)
                    .font(.caption)
                    .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if state.isExpanded {
                bearingInfoRow(
                    label: "map:",
                    primaryLine: state.mapLine,
                    secondaryLine: state.mapElevationLine,
                    toastMessage: "Copied map coordinates",
                    style: style
                )
                bearingInfoRow(
                    label: "loc:",
                    primaryLine: state.locationLine,
                    primarySuffix: state.locationAccuracy,
                    secondaryLine: state.locationElevationLine,
                    toastMessage: "Copied location coordinates",
                    style: style
                )
            }
        }
        .frame(minWidth: MapChromeLayout.bearingBoxMinWidth, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, MapChromeLayout.bearingBoxHorizontalPadding)
        .padding(.vertical, state.isExpanded ? MapChromeLayout.bearingBoxExpandedVerticalPadding : MapChromeLayout.bearingBoxVerticalPadding)
        .background(chromeColor(for: style.backgroundRole).opacity(style.backgroundOpacity), in: RoundedRectangle(cornerRadius: MapChromeLayout.bearingBoxCornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: MapChromeLayout.bearingBoxCornerRadius, style: .continuous))
        .accessibilityLabel("Bearing box")
        .sensoryFeedback(.success, trigger: copyFeedbackID)
    }

    @ViewBuilder
    private func bearingInfoRow(
        label: String,
        primaryLine: MapBearingBoxLine,
        primarySuffix: String? = nil,
        secondaryLine: String,
        toastMessage: String,
        style: MapChromeButtonStyleState
    ) -> some View {
        VStack(alignment: .leading, spacing: MapChromeLayout.bearingBoxExpandedLineSpacing) {
            HStack(alignment: .top, spacing: 8) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                    .frame(width: 32, alignment: .leading)
                Button {
                    guard let copyText = primaryLine.copyText else {
                        return
                    }
                    UIPasteboard.general.string = copyText
                    onToast(toastMessage)
                    copyFeedbackID += 1
                } label: {
                    HStack(spacing: 4) {
                        Text(primaryLine.text)
                        if let primarySuffix {
                            Text(primarySuffix)
                                .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
                }
                .buttonStyle(.plain)
                .disabled(primaryLine.copyText == nil)
            }
            HStack(alignment: .top, spacing: 8) {
                Spacer()
                    .frame(width: 32)
                Text(secondaryLine)
                    .font(.caption)
                    .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
            }
        }
    }
}

struct MapSceneActionDockView: View {
    let state: MapActionDockPresentationState
    let onMenuTap: () -> Void
    let onMainMenuTap: () -> Void
    let onPlansTap: () -> Void
    let onRecordingsTap: () -> Void
    let onRecordTap: () -> Void
    let onPlanTap: () -> Void
    let onCollabPlanTap: () -> Void
    let onDownloadRegionTap: () -> Void
    let onLayersTap: () -> Void
    let onOverlayToggle: () -> Void
    let onStopLineTracking: () -> Void
    let onLocationTap: () -> Void

    var body: some View {
        VStack(alignment: state.side.horizontalAlignment, spacing: MapChromeLayout.dockVerticalSpacing) {
            if state.isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Menus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MapChromeStyle.foreground.opacity(0.72))
                    if let mainMenuItem = state.menuItems.first {
                        actionButton(mainMenuItem)
                    }
                    VStack(spacing: 6) {
                        ForEach(state.menuItems.dropFirst(), id: \.title) { item in
                            actionButton(item)
                        }
                    }
                    .tutorialTarget(.mapActionDockViews)
                    Spacer()
                        .frame(height: 4)
                    Text("Tools")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MapChromeStyle.foreground.opacity(0.72))
                    VStack(spacing: 6) {
                        ForEach(state.toolItems.prefix(2), id: \.title) { item in
                            actionButton(item)
                        }
                    }
                    .tutorialTarget(.mapActionDockModes)
                    ForEach(state.toolItems.dropFirst(2), id: \.title) { item in
                        actionButton(item)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(alignment: state.side.horizontalAlignment, spacing: MapChromeLayout.dockVerticalSpacing) {
                    ForEach(state.utilityKinds, id: \.rawValue) { kind in
                        utilityButton(for: kind)
                    }
                }
            }

            let menuButtonStyle = resolveMapActionDockMenuButtonStyle()
            Button(action: onMenuTap) {
                Image(systemName: state.isExpanded ? "xmark" : "line.3.horizontal")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(chromeColor(for: menuButtonStyle.foregroundRole).opacity(menuButtonStyle.foregroundOpacity))
                    .frame(width: MapChromeLayout.menuButtonSize, height: MapChromeLayout.menuButtonSize)
                    .background(chromeColor(for: menuButtonStyle.backgroundRole).opacity(menuButtonStyle.backgroundOpacity), in: Circle())
            }
            .buttonStyle(.plain)
            .tutorialTarget(.mapActionDockMenuButton)
        }
        .accessibilityLabel("Action dock")
    }

    @ViewBuilder
    private func actionButton(_ item: MapActionDockItem) -> some View {
        let style = resolveMapActionDockRowButtonStyle(isEnabled: item.isEnabled)

        Button(action: { handleActionTap(for: item) }) {
            HStack(spacing: 10) {
                Image(systemName: item.systemImageName)
                    .frame(width: 18, height: 18)
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .frame(width: MapChromeLayout.actionButtonWidth, height: MapChromeLayout.actionButtonHeight)
            .padding(.horizontal, 10)
            .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
            .background(chromeColor(for: style.backgroundRole).opacity(style.backgroundOpacity), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(Color(uiColor: .separator).opacity(0.3), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
    }

    private func handleActionTap(for item: MapActionDockItem) {
        guard item.isEnabled else {
            return
        }

        switch item.action {
        case .mainMenu:
            onMainMenuTap()
            onMenuTap()
        case .plans:
            onPlansTap()
            onMenuTap()
        case .recordings:
            onRecordingsTap()
            onMenuTap()
        case .record:
            onRecordTap()
            onMenuTap()
        case .plan:
            onPlanTap()
            onMenuTap()
        case .collabPlan:
            onCollabPlanTap()
            onMenuTap()
        case .downloadRegion:
            onDownloadRegionTap()
            onMenuTap()
        case nil:
            break
        }
    }

    @ViewBuilder
    private func utilityButton(for kind: MapActionDockUtilityKind) -> some View {
        let style = resolveMapActionDockUtilityButtonStyle(
            kind: kind,
            overlayVisible: state.overlayVisible,
            followMode: state.followMode
        )

        switch kind {
        case .stopLineTracking:
            circularUtilityButton(
                systemImageName: "point.topleft.down.curvedto.point.bottomright.up",
                style: style,
                accessibilityLabel: "Stop line tracking",
                action: onStopLineTracking
            )
        case .overlayVisibility:
            circularUtilityButton(
                systemImageName: state.overlayVisible ? "eye" : "eye.slash",
                style: style,
                accessibilityLabel: state.overlayVisible ? "Hide map overlays" : "Show map overlays",
                action: onOverlayToggle
            )
        case .layers:
            Button(action: onLayersTap) {
                circularSymbol(systemImageName: "square.3.layers.3d", style: style)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open map layers")
        case .location:
            circularUtilityButton(
                systemImageName: locationSymbolName,
                style: style,
                accessibilityLabel: "Center on user location",
                action: onLocationTap
            )
        }
    }

    private var locationSymbolName: String {
        switch state.followMode {
        case .none:
            "location"
        case .tracking:
            "location.fill"
        case .trackingCompass:
            "location.north.line.fill"
        }
    }

    @ViewBuilder
    private func circularUtilityButton(
        systemImageName: String,
        style: MapChromeButtonStyleState,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            circularSymbol(systemImageName: systemImageName, style: style)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func circularSymbol(systemImageName: String, style: MapChromeButtonStyleState) -> some View {
        Image(systemName: systemImageName)
            .font(.title3.weight(.semibold))
            .foregroundStyle(chromeColor(for: style.foregroundRole).opacity(style.foregroundOpacity))
            .frame(width: MapChromeLayout.utilityButtonSize, height: MapChromeLayout.utilityButtonSize)
            .background(chromeColor(for: style.backgroundRole).opacity(style.backgroundOpacity), in: Circle())
    }
}

struct MapSceneRecordingStatusChipView: View {
    let isPaused: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Image(systemName: "record.circle.fill")
                .font(.title2)
                .foregroundStyle(isPaused ? Color.gray : Color.red)
                .frame(width: MapChromeLayout.statusChipSize, height: MapChromeLayout.statusChipSize)
                .background(MapChromeStyle.secondaryBackground, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPaused ? "Recording paused" : "Recording in progress")
    }
}

struct MapSceneFreehandStatusChipView: View {
    var body: some View {
        Image(systemName: "pencil")
            .font(.title3.weight(.semibold))
            .foregroundStyle(MapChromeStyle.foreground)
            .frame(width: MapChromeLayout.statusChipSize, height: MapChromeLayout.statusChipSize)
            .background(MapChromeStyle.secondaryBackground, in: Circle())
            .accessibilityLabel("Freehand drawing active")
    }
}

struct MapSceneToastView: View {
    @Environment(\.appActiveColor) private var activeColor

    let message: String

    var body: some View {
        Text(message)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(activeColor, in: Capsule())
    }
}
