import SwiftUI
import UIKit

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
