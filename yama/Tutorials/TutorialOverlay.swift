import SwiftUI
import UIKit

private struct TutorialTargetTapHandlerKey: EnvironmentKey {
    static let defaultValue: ((TutorialTargetID) -> Void)? = nil
}

private extension EnvironmentValues {
    var tutorialTargetTapHandler: ((TutorialTargetID) -> Void)? {
        get { self[TutorialTargetTapHandlerKey.self] }
        set { self[TutorialTargetTapHandlerKey.self] = newValue }
    }
}

private struct TutorialTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [TutorialTargetID: Anchor<CGRect>] = [:]

    static func reduce(
        value: inout [TutorialTargetID: Anchor<CGRect>],
        nextValue: () -> [TutorialTargetID: Anchor<CGRect>]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct TutorialCardSizePreferenceKey: PreferenceKey {
    static let defaultValue = CGSize.zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

private enum TutorialOverlayStyle {
    static let spotlightPadding: CGFloat = 10
    static let spotlightCornerRadius: CGFloat = 14
}

private struct TutorialVisualStyle {
    let scrimColor: Color
    let scrimOpacity: Double
    let blurredScrimOpacity: Double
    let usesBlurredScrim: Bool
    let glowOpacity: Double
    let glowLineWidth: CGFloat
    let glowBlurRadius: CGFloat
    let cardBorderOpacity: Double
    let cardShadowOpacity: Double
    let cardShadowRadius: CGFloat

    init(colorScheme: ColorScheme) {
        switch colorScheme {
        case .dark:
            scrimColor = Color(white: 0.12)
            scrimOpacity = 0.70
            blurredScrimOpacity = 0.80
            usesBlurredScrim = true
            glowOpacity = 0.26
            glowLineWidth = 7
            glowBlurRadius = 4
            cardBorderOpacity = 0.28
            cardShadowOpacity = 0.5
            cardShadowRadius = 24
        default:
            scrimColor = .black
            scrimOpacity = 0.68
            blurredScrimOpacity = 0
            usesBlurredScrim = false
            glowOpacity = 0.14
            glowLineWidth = 5
            glowBlurRadius = 2
            cardBorderOpacity = 0.16
            cardShadowOpacity = 0.22
            cardShadowRadius = 18
        }
    }
}

private struct TutorialTargetModifier: ViewModifier {
    let id: TutorialTargetID
    @Environment(\.tutorialTargetTapHandler) private var onTargetTap

    func body(content: Content) -> some View {
        content
            .transformAnchorPreference(key: TutorialTargetPreferenceKey.self, value: .bounds) { anchors, anchor in
                anchors[id] = anchor
            }
            .simultaneousGesture(TapGesture().onEnded {
                onTargetTap?(id)
            })
    }
}

extension View {
    func tutorialTarget(_ id: TutorialTargetID) -> some View {
        modifier(TutorialTargetModifier(id: id))
    }

    @ViewBuilder
    func tutorialTarget(_ id: TutorialTargetID?) -> some View {
        if let id {
            tutorialTarget(id)
        } else {
            self
        }
    }
}

struct TutorialOverlayHost<Content: View>: View {
    let coordinator: TutorialCoordinator
    @ViewBuilder let content: () -> Content

    @State private var communityTabFrame: CGRect?

    var body: some View {
        content()
            .environment(\.tutorialTargetTapHandler, handleTargetTap)
            .background {
                NativeTabTargetReader(
                    accessibilityIdentifier: NativeTabTargetReader.communityAccessibilityID,
                    tabTitle: MainMenuTab.community.presentation.title,
                    isActive: coordinator.currentStep?.target == .mainMenuCommunityTab
                ) { frame in
                    communityTabFrame = frame
                }
            }
            .overlayPreferenceValue(TutorialTargetPreferenceKey.self) { anchors in
                GeometryReader { proxy in
                    if let step = coordinator.currentStep {
                        let targetFrame = step.target.flatMap { target -> CGRect? in
                            if target == .mainMenuCommunityTab {
                                return communityTabFrame
                            }
                            return anchors[target].map { proxy[$0] }
                        }
                        let hostFrame = proxy.frame(in: .global)
                        TutorialOverlay(
                            step: step,
                            stepIndex: coordinator.currentStepIndex,
                            stepCount: coordinator.activeTutorial?.steps.count ?? 0,
                            targetFrame: targetFrame,
                            targetFrameInGlobalSpace: targetFrame.map {
                                $0.offsetBy(dx: hostFrame.minX, dy: hostFrame.minY)
                            },
                            containerSize: proxy.size,
                            safeAreaInsets: proxy.safeAreaInsets,
                            canGoBack: coordinator.canGoBack,
                            onBack: coordinator.back,
                            onNext: coordinator.next
                        )
                        .transition(.opacity)
                    }
                }
            }
    }

    private func handleTargetTap(_ targetID: TutorialTargetID) {
        Task { @MainActor in
            coordinator.advanceIfActiveTargetTapped(targetID)
        }
    }
}

private struct TutorialOverlay: View {
    let step: TutorialStep
    let stepIndex: Int
    let stepCount: Int
    let targetFrame: CGRect?
    let targetFrameInGlobalSpace: CGRect?
    let containerSize: CGSize
    let safeAreaInsets: EdgeInsets
    let canGoBack: Bool
    let onBack: () -> Void
    let onNext: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appActiveColor) private var activeColor
    @Environment(\.colorScheme) private var colorScheme
    @AccessibilityFocusState private var isCardFocused: Bool
    @State private var cardSize = CGSize.zero

    private var spotlightFrame: CGRect? {
        targetFrame?.insetBy(
            dx: -TutorialOverlayStyle.spotlightPadding,
            dy: -TutorialOverlayStyle.spotlightPadding
        )
    }

    private var spotlightFrameInGlobalSpace: CGRect? {
        targetFrameInGlobalSpace?.insetBy(
            dx: -TutorialOverlayStyle.spotlightPadding,
            dy: -TutorialOverlayStyle.spotlightPadding
        )
    }

    private var visualStyle: TutorialVisualStyle {
        TutorialVisualStyle(colorScheme: colorScheme)
    }

    private var cardWidth: CGFloat {
        max(0, min(320, containerSize.width - 32))
    }

    private var nextButtonTitle: String {
        stepIndex == stepCount - 1 ? "Done" : "Next"
    }

    private var showsNextButton: Bool {
        shouldShowTutorialNextButton(for: step)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TutorialDimmer(
                spotlightFrameInGlobalSpace: spotlightFrameInGlobalSpace,
                visualStyle: visualStyle
            )
            .allowsHitTesting(false)

            if let spotlightFrame {
                TutorialSpotlightDecoration(
                    spotlightFrame: spotlightFrame,
                    activeColor: activeColor,
                    visualStyle: visualStyle
                )
                .allowsHitTesting(false)
            }

            TutorialInteractionShield(
                spotlightFrame: spotlightFrame,
                allowsTargetInteraction: step.allowsTargetTap
            )

            TutorialCard(
                title: step.title,
                message: step.body,
                progressText: "Step \(stepIndex + 1) of \(stepCount)",
                activeColor: activeColor,
                visualStyle: visualStyle,
                width: cardWidth,
                canGoBack: canGoBack,
                nextButtonTitle: showsNextButton ? nextButtonTitle : nil,
                onBack: onBack,
                onNext: showsNextButton ? onNext : nil
            )
            .background {
                GeometryReader { cardProxy in
                    Color.clear.preference(
                        key: TutorialCardSizePreferenceKey.self,
                        value: cardProxy.size
                    )
                }
            }
            .onPreferenceChange(TutorialCardSizePreferenceKey.self) { cardSize = $0 }
            .position(cardCenter())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: spotlightFrame)
            .accessibilityFocused($isCardFocused)
            .accessibilityAddTraits(.isModal)
            .onAppear {
                isCardFocused = true
            }
            .onChange(of: stepIndex) {
                isCardFocused = false
                Task { @MainActor in
                    isCardFocused = true
                }
            }
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
        .allowsHitTesting(true)
    }

    private func cardCenter() -> CGPoint {
        let size = cardSize == .zero ? CGSize(width: cardWidth, height: 180) : cardSize
        let safeFrame = CGRect(
            x: 16,
            y: safeAreaInsets.top + 16,
            width: max(0, containerSize.width - 32),
            height: max(0, containerSize.height - safeAreaInsets.top - safeAreaInsets.bottom - 32)
        )
        guard spotlightFrame != nil else {
            return CGPoint(x: safeFrame.midX, y: safeFrame.midY)
        }
        let origin = resolvedCardOrigin(cardSize: size, safeFrame: safeFrame)
        return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    }

    private func resolvedCardOrigin(cardSize: CGSize, safeFrame: CGRect) -> CGPoint {
        switch step.placement {
        case .topTrailing:
            return CGPoint(x: safeFrame.maxX - cardSize.width, y: safeFrame.minY)
        case .bottomTrailing:
            return CGPoint(x: safeFrame.maxX - cardSize.width, y: safeFrame.maxY - cardSize.height)
        default:
            break
        }

        let placements = preferredPlacements()
        guard let spotlightFrame else {
            return clampedCardOrigin(.zero, cardSize: cardSize, safeFrame: safeFrame)
        }

        for placement in placements {
            let origin = clampedCardOrigin(
                cardOrigin(for: placement, cardSize: cardSize),
                cardSize: cardSize,
                safeFrame: safeFrame
            )
            let cardFrame = CGRect(origin: origin, size: cardSize)
            if cardFrame.intersects(spotlightFrame) == false {
                return origin
            }
        }

        return clampedCardOrigin(
            cardOrigin(for: placements[0], cardSize: cardSize),
            cardSize: cardSize,
            safeFrame: safeFrame
        )
    }

    private func clampedCardOrigin(_ origin: CGPoint, cardSize: CGSize, safeFrame: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(origin.x, safeFrame.minX), max(safeFrame.minX, safeFrame.maxX - cardSize.width)),
            y: min(max(origin.y, safeFrame.minY), max(safeFrame.minY, safeFrame.maxY - cardSize.height))
        )
    }

    private func preferredPlacements() -> [TutorialCardPlacement] {
        switch step.placement {
        case .above:
            [.above, .below, .leading, .trailing]
        case .below:
            [.below, .above, .leading, .trailing]
        case .leading:
            [.leading, .trailing, .above, .below]
        case .trailing:
            [.trailing, .leading, .above, .below]
        case .topTrailing, .bottomTrailing:
            []
        case .automatic:
            [.below, .above, .leading, .trailing]
        }
    }

    private func cardOrigin(for placement: TutorialCardPlacement, cardSize: CGSize) -> CGPoint {
        guard let spotlightFrame else {
            return .zero
        }
        let gap: CGFloat = 20
        switch placement {
        case .above:
            return CGPoint(x: spotlightFrame.midX - cardSize.width / 2, y: spotlightFrame.minY - cardSize.height - gap)
        case .below, .automatic:
            return CGPoint(x: spotlightFrame.midX - cardSize.width / 2, y: spotlightFrame.maxY + gap)
        case .leading:
            return CGPoint(x: spotlightFrame.minX - cardSize.width - gap, y: spotlightFrame.midY - cardSize.height / 2)
        case .trailing:
            return CGPoint(x: spotlightFrame.maxX + gap, y: spotlightFrame.midY - cardSize.height / 2)
        case .topTrailing, .bottomTrailing:
            return .zero
        }
    }
}

private struct TutorialInteractionShield: View {
    let spotlightFrame: CGRect?
    let allowsTargetInteraction: Bool

    var body: some View {
        if allowsTargetInteraction, let spotlightFrame {
            Color.clear
                .contentShape(
                    TutorialInteractionShieldShape(spotlightFrame: spotlightFrame),
                    eoFill: true
                )
                .onTapGesture {}
        } else {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {}
        }
    }
}

private struct TutorialInteractionShieldShape: Shape {
    let spotlightFrame: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addPath(
            Path(
                roundedRect: spotlightFrame,
                cornerRadius: TutorialOverlayStyle.spotlightCornerRadius,
                style: .continuous
            )
        )
        return path
    }
}

private struct TutorialSpotlightDecoration: View {
    let spotlightFrame: CGRect
    let activeColor: Color
    let visualStyle: TutorialVisualStyle

    var body: some View {
        let spotlightShape = RoundedRectangle(
            cornerRadius: TutorialOverlayStyle.spotlightCornerRadius,
            style: .continuous
        )

        ZStack {
            spotlightShape
                .stroke(
                    activeColor.opacity(visualStyle.glowOpacity),
                    lineWidth: visualStyle.glowLineWidth
                )
                .blur(radius: visualStyle.glowBlurRadius)

            spotlightShape
                .stroke(activeColor, lineWidth: 2)
        }
        .frame(width: spotlightFrame.width, height: spotlightFrame.height)
        .position(x: spotlightFrame.midX, y: spotlightFrame.midY)
        .accessibilityHidden(true)
    }
}

private struct TutorialDimmerMaskShape: Shape {
    let spotlightFrame: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addPath(
            Path(
                roundedRect: spotlightFrame,
                cornerRadius: TutorialOverlayStyle.spotlightCornerRadius,
                style: .continuous
            )
        )
        return path
    }
}

private struct TutorialDimmer: View {
    let spotlightFrameInGlobalSpace: CGRect?
    let visualStyle: TutorialVisualStyle

    var body: some View {
        GeometryReader { proxy in
            let dimmerFrame = proxy.frame(in: .global)
            let spotlightFrame = spotlightFrameInGlobalSpace?.offsetBy(
                dx: -dimmerFrame.minX,
                dy: -dimmerFrame.minY
            )

            ZStack {
                if visualStyle.usesBlurredScrim, let spotlightFrame {
                    TutorialDimmerMaskShape(spotlightFrame: spotlightFrame)
                        .fill(.ultraThinMaterial, style: FillStyle(eoFill: true))
                        .opacity(visualStyle.blurredScrimOpacity)
                } else if visualStyle.usesBlurredScrim {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .opacity(visualStyle.blurredScrimOpacity)
                }

                Canvas { context, size in
                    context.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .color(visualStyle.scrimColor.opacity(visualStyle.scrimOpacity))
                    )
                    if let spotlightFrame {
                        context.blendMode = .destinationOut
                        context.fill(
                            Path(
                                roundedRect: spotlightFrame,
                                cornerRadius: TutorialOverlayStyle.spotlightCornerRadius,
                                style: .continuous
                            ),
                            with: .color(.white)
                        )
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct TutorialCard: View {
    let title: String
    let message: String
    let progressText: String
    let activeColor: Color
    let visualStyle: TutorialVisualStyle
    let width: CGFloat
    let canGoBack: Bool
    let nextButtonTitle: String?
    let onBack: () -> Void
    let onNext: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(progressText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(title)
                .font(.headline)
                .foregroundStyle(activeColor)

            Text(message)
                .font(.body)
                .foregroundStyle(.primary)

            HStack {
                Button("Back", action: onBack)
                    .buttonStyle(.bordered)
                    .disabled(!canGoBack)

                if let nextButtonTitle, let onNext {
                    Spacer(minLength: 12)

                    Button(nextButtonTitle, action: onNext)
                        .buttonStyle(.borderedProminent)
                }
            }
            .tint(activeColor)
        }
        .padding(20)
        .frame(width: width, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(visualStyle.cardBorderOpacity), lineWidth: 1)
        }
        .shadow(color: .black.opacity(visualStyle.cardShadowOpacity), radius: visualStyle.cardShadowRadius, y: 8)
        .accessibilityElement(children: .contain)
    }
}


/// Reports the frame of a native tab item in the tutorial host's coordinates.
/// No assumptions about tab order, tab widths, or whether the bar is at the top or bottom.
@MainActor
struct NativeTabTargetReader: UIViewRepresentable {
    static let communityAccessibilityID = "mainMenu.community.tab"

    let accessibilityIdentifier: String
    let tabTitle: String
    let isActive: Bool
    let onFrameChange: @MainActor (CGRect?) -> Void

    func makeUIView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: TrackingView, context: Context) {
        view.configure(
            accessibilityIdentifier: accessibilityIdentifier,
            tabTitle: tabTitle,
            isActive: isActive,
            onFrameChange: onFrameChange
        )
    }

    @MainActor
    final class TrackingView: UIView {
        private var targetIdentifier = ""
        private var tabTitle = ""
        private var isActive = false
        private var onFrameChange: (@MainActor (CGRect?) -> Void)?
        private var lastFrame: CGRect?
        private var refreshScheduled = false

        func configure(
            accessibilityIdentifier: String,
            tabTitle: String,
            isActive: Bool,
            onFrameChange: @MainActor @escaping (CGRect?) -> Void
        ) {
            self.onFrameChange = onFrameChange
            if targetIdentifier != accessibilityIdentifier || self.tabTitle != tabTitle {
                lastFrame = nil
            }
            targetIdentifier = accessibilityIdentifier
            self.tabTitle = tabTitle
            self.isActive = isActive

            if isActive {
                scheduleRefresh()
            } else {
                publish(nil)
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            scheduleRefresh()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleRefresh()
        }

        private func scheduleRefresh() {
            guard isActive, !refreshScheduled else { return }
            refreshScheduled = true

            // Query after UIKit has committed its tab-bar layout, not during layoutSubviews.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshScheduled = false
                guard self.isActive else { return }
                self.publish(
                    self.window.flatMap {
                        NativeTabTargetGeometry.frame(
                            for: self.targetIdentifier,
                            tabTitle: self.tabTitle,
                            in: $0,
                            relativeTo: self
                        )
                    }
                )
            }
        }

        private func publish(_ frame: CGRect?) {
            guard frame != lastFrame else { return }
            lastFrame = frame
            onFrameChange?(frame)
        }
    }
}

/// Uses public accessibility and UIView APIs only; never inspects private view classes.
@MainActor
enum NativeTabTargetGeometry {
    static func frame(
        for identifier: String,
        tabTitle: String,
        in root: UIView,
        relativeTo reader: UIView
    ) -> CGRect? {
        if let identified = identifiedFrame(in: root, identifier: identifier, relativeTo: reader) {
            return identified
        }

        // Some tab-bar implementations expose the identifier on UITabBarItem rather
        // than the visible control. Resolve the model by title/identifier, then
        // measure its accessible UIControl, without relying on item position.
        return nativeTabBarFrame(
            in: root,
            identifier: identifier,
            title: tabTitle,
            relativeTo: reader
        )
    }

    private static func identifiedFrame(
        in view: UIView,
        identifier: String,
        relativeTo reader: UIView
    ) -> CGRect? {
        guard isVisible(view) else { return nil }

        if view.accessibilityIdentifier == identifier,
           let frame = valid(view.convert(view.bounds, to: reader), relativeTo: reader) {
            return frame
        }

        for element in view.accessibilityElements ?? [] {
            if let elementView = element as? UIView,
               isVisible(elementView),
               elementView.accessibilityIdentifier == identifier,
               let frame = valid(elementView.convert(elementView.bounds, to: reader), relativeTo: reader) {
                return frame
            }
            if let element = element as? UIAccessibilityElement,
               element.accessibilityIdentifier == identifier,
               let window = reader.window {
                let inWindow = window.convert(element.accessibilityFrame, from: window.screen.coordinateSpace)
                if let frame = valid(reader.convert(inWindow, from: window), relativeTo: reader) {
                    return frame
                }
            }
        }

        for child in view.subviews {
            if let frame = identifiedFrame(in: child, identifier: identifier, relativeTo: reader) {
                return frame
            }
        }
        return nil
    }

    private static func nativeTabBarFrame(
        in view: UIView,
        identifier: String,
        title: String,
        relativeTo reader: UIView
    ) -> CGRect? {
        guard isVisible(view) else { return nil }

        if let tabBar = view as? UITabBar,
           tabBar.items?.contains(where: {
               $0.accessibilityIdentifier == identifier || $0.title == title
           }) == true {
            let controls = visibleDescendants(of: tabBar).filter {
                $0 is UIControl && (
                    $0.accessibilityIdentifier == identifier ||
                    $0.accessibilityLabel == title
                )
            }
            if controls.count == 1,
               let frame = valid(controls[0].convert(controls[0].bounds, to: reader), relativeTo: reader) {
                return frame
            }
        }

        for child in view.subviews {
            if let frame = nativeTabBarFrame(in: child, identifier: identifier, title: title, relativeTo: reader) {
                return frame
            }
        }
        return nil
    }

    private static func visibleDescendants(of view: UIView) -> [UIView] {
        view.subviews.flatMap { child -> [UIView] in
            guard isVisible(child) else { return [] }
            return [child] + visibleDescendants(of: child)
        }
    }

    private static func isVisible(_ view: UIView) -> Bool {
        !view.isHidden && view.alpha > 0.01 && !view.accessibilityElementsHidden
    }

    private static func valid(_ frame: CGRect, relativeTo reader: UIView) -> CGRect? {
        guard frame.width.isFinite, frame.height.isFinite,
              frame.minX.isFinite, frame.minY.isFinite,
              frame.width > 1, frame.height > 1,
              frame.width <= max(reader.bounds.width * 0.6, 200),
              frame.height <= 150,
              frame.intersects(reader.bounds.insetBy(dx: -80, dy: -80)) else {
            return nil
        }
        return frame
    }
}
