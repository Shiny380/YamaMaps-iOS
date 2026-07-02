import SwiftUI
import UIKit

enum MapChromeStyle {
    static let background = AppTheme.chromeDarkGray.opacity(0.92)
    static let foreground = Color.white
    static let disabledForeground = Color(.lightGray)
}

enum MapChromeLayout {
    static let bearingBoxMinWidth: CGFloat = 150
    static let bearingBoxHorizontalPadding: CGFloat = 8
    static let bearingBoxVerticalPadding: CGFloat = 6
    static let bearingBoxCornerRadius: CGFloat = 20
    static let bearingBoxChevronTrailingInset: CGFloat = 16
    static let dockVerticalSpacing: CGFloat = 8
}

struct MapBearingBoxPresentationState: Equatable, Sendable {
    let headingLine: String
    let currentCanvasName: String?
    let lineTrackingDisplay: String?
    let isExpanded: Bool
    let mapLine: MapBearingBoxLine
    let mapElevationLine: String
    let locationLine: MapBearingBoxLine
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
        self.currentCanvasName = input.uiState.activityState == .draw
            ? (input.currentCanvasName ?? "New / unsaved canvas")
            : nil
        self.lineTrackingDisplay = input.lineTrackingDisplay
        self.isExpanded = bearingBoxState.isExpanded
        self.mapLine = content.mapLine
        self.mapElevationLine = content.mapElevationLine
        self.locationLine = content.locationLine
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

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: onExpandedChange) {
                ZStack {
                    Text(state.headingLine)
                        .font(.caption)
                        .foregroundStyle(MapChromeStyle.foreground)
                        .frame(maxWidth: .infinity, alignment: .center)

                    HStack {
                        Spacer(minLength: 0)
                        Image(systemName: state.isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(MapChromeStyle.foreground)
                    }
                }
                .frame(minWidth: MapChromeLayout.bearingBoxMinWidth)
            }
            .buttonStyle(.plain)

            if let currentCanvasName = state.currentCanvasName {
                Text(currentCanvasName)
                    .font(.caption)
                    .foregroundStyle(MapChromeStyle.foreground)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if let lineTrackingDisplay = state.lineTrackingDisplay {
                Text(lineTrackingDisplay)
                    .font(.caption)
                    .foregroundStyle(MapChromeStyle.foreground)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if state.isExpanded {
                bearingInfoRow(
                    label: "map:",
                    primaryLine: state.mapLine,
                    secondaryLine: state.mapElevationLine,
                    toastMessage: "Copied map coordinates"
                )
                bearingInfoRow(
                    label: "loc:",
                    primaryLine: state.locationLine,
                    secondaryLine: state.locationElevationLine,
                    toastMessage: "Copied location coordinates"
                )
            }
        }
        .frame(minWidth: MapChromeLayout.bearingBoxMinWidth, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, MapChromeLayout.bearingBoxHorizontalPadding)
        .padding(.vertical, MapChromeLayout.bearingBoxVerticalPadding)
        .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: MapChromeLayout.bearingBoxCornerRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: MapChromeLayout.bearingBoxCornerRadius, style: .continuous))
        .accessibilityLabel("Bearing box")
    }

    @ViewBuilder
    private func bearingInfoRow(
        label: String,
        primaryLine: MapBearingBoxLine,
        secondaryLine: String,
        toastMessage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .top, spacing: 8) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .frame(width: 32, alignment: .leading)
                Button {
                    guard let copyText = primaryLine.copyText else {
                        return
                    }
                    UIPasteboard.general.string = copyText
                    onToast(toastMessage)
                } label: {
                    Text(primaryLine.text)
                        .font(.caption)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(primaryLine.copyText == nil)
            }
            HStack(alignment: .top, spacing: 8) {
                Spacer()
                    .frame(width: 32)
                Text(secondaryLine)
                    .font(.caption)
                    .foregroundStyle(.white)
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
                    ForEach(state.menuItems, id: \.title) { item in
                        actionButton(item)
                    }
                    Spacer()
                        .frame(height: 4)
                    Text("Tools")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MapChromeStyle.foreground.opacity(0.72))
                    ForEach(state.toolItems, id: \.title) { item in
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

            Button(action: onMenuTap) {
                Image(systemName: state.isExpanded ? "xmark" : "line.3.horizontal")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(MapChromeStyle.foreground)
                    .frame(width: 56, height: 56)
                    .background(MapChromeStyle.background, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityLabel("Action dock")
    }

    @ViewBuilder
    private func actionButton(_ item: MapActionDockItem) -> some View {
        Button(action: { handleActionTap(for: item) }) {
            HStack(spacing: 10) {
                Image(systemName: item.systemImageName)
                    .frame(width: 18, height: 18)
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .frame(width: 180, height: 44)
            .padding(.horizontal, 10)
            .foregroundStyle(item.isEnabled ? MapChromeStyle.foreground : MapChromeStyle.disabledForeground)
            .background(MapChromeStyle.background, in: Capsule())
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
        switch kind {
        case .stopLineTracking:
            circularUtilityButton(
                systemImageName: "point.topleft.down.curvedto.point.bottomright.up",
                background: MapChromeStyle.background,
                foreground: MapChromeStyle.foreground,
                accessibilityLabel: "Stop line tracking",
                action: onStopLineTracking
            )
        case .overlayVisibility:
            circularUtilityButton(
                systemImageName: state.overlayVisible ? "eye" : "eye.slash",
                background: MapChromeStyle.background,
                foreground: state.overlayVisible ? MapChromeStyle.foreground : MapChromeStyle.disabledForeground,
                accessibilityLabel: state.overlayVisible ? "Hide map overlays" : "Show map overlays",
                action: onOverlayToggle
            )
        case .layers:
            Button(action: onLayersTap) {
                circularSymbol(
                    systemImageName: "square.3.layers.3d",
                    background: MapChromeStyle.background,
                    foreground: MapChromeStyle.foreground
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open map layers")
        case .location:
            circularUtilityButton(
                systemImageName: locationSymbolName,
                background: locationBackground,
                foreground: locationForeground,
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

    private var locationBackground: Color {
        state.followMode == .none ? MapChromeStyle.background : .accentColor
    }

    private var locationForeground: Color {
        state.followMode == .none ? MapChromeStyle.disabledForeground : MapChromeStyle.foreground
    }

    @ViewBuilder
    private func circularUtilityButton(
        systemImageName: String,
        background: Color,
        foreground: Color,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            circularSymbol(systemImageName: systemImageName, background: background, foreground: foreground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func circularSymbol(systemImageName: String, background: Color, foreground: Color) -> some View {
        Image(systemName: systemImageName)
            .font(.title3.weight(.semibold))
            .foregroundStyle(foreground)
            .frame(width: 40, height: 40)
            .background(background, in: Circle())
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
                .frame(width: 38, height: 38)
                .background(MapChromeStyle.background, in: Circle())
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
            .frame(width: 38, height: 38)
            .background(MapChromeStyle.background, in: Circle())
            .accessibilityLabel("Freehand drawing active")
    }
}

struct MapSceneToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.caption.weight(.semibold))
            .foregroundStyle(MapChromeStyle.foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(MapChromeStyle.background, in: Capsule())
    }
}
