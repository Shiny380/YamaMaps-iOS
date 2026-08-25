import SwiftUI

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

private enum TutorialTargetFrameResolver {
    private static let mainMenuTabCount: CGFloat = 5
    private static let communityTabIndex: CGFloat = 2
    private static let tabItemHeight: CGFloat = 56
    private static let standardTabItemHeight: CGFloat = 49

    static func resolve(
        _ targetID: TutorialTargetID,
        anchors: [TutorialTargetID: Anchor<CGRect>],
        proxy: GeometryProxy
    ) -> CGRect? {
        if let anchor = anchors[targetID] {
            return proxy[anchor]
        }

        guard targetID == .mainMenuCommunityTab else {
            return nil
        }

        let tabWidth = proxy.size.width / mainMenuTabCount
        let tabBarTop = proxy.size.height - proxy.safeAreaInsets.bottom
        return CGRect(
            x: tabWidth * communityTabIndex,
            y: tabBarTop - (tabItemHeight - standardTabItemHeight) / 2,
            width: tabWidth,
            height: tabItemHeight
        )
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

    var body: some View {
        content()
            .environment(\.tutorialTargetTapHandler, handleTargetTap)
            .overlayPreferenceValue(TutorialTargetPreferenceKey.self) { anchors in
                GeometryReader { proxy in
                    if let step = coordinator.currentStep {
                        let targetFrame = step.target.flatMap {
                            TutorialTargetFrameResolver.resolve(
                                $0,
                                anchors: anchors,
                                proxy: proxy
                            )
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
