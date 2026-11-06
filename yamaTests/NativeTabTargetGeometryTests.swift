import Testing
import UIKit
@testable import yama

@MainActor
struct NativeTabTargetGeometryTests {
    private let id = NativeTabTargetReader.communityAccessibilityID

    @Test func usesMeasuredNativeControlFrameRatherThanTabIndex() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let reader = UIView(frame: root.bounds)
        root.addSubview(reader)

        let tabBar = UIView(frame: CGRect(x: 20, y: 720, width: 360, height: 60))
        root.addSubview(tabBar)

        let unrelated = UIControl(frame: CGRect(x: 10, y: 0, width: 60, height: 60))
        unrelated.accessibilityIdentifier = "mainMenu.library.tab"
        tabBar.addSubview(unrelated)

        let community = UIControl(frame: CGRect(x: 220, y: 4, width: 68, height: 50))
        community.accessibilityIdentifier = id
        tabBar.addSubview(community)

        let frame = NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        )
        #expect(frame == CGRect(x: 240, y: 724, width: 68, height: 50))

        community.frame.origin.x = 145
        let movedFrame = NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        )
        #expect(movedFrame?.minX == 165)
    }

    @Test func findsCommunityFromNativeTabItemsWithoutAccessibleControlLabels() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 500, height: 900))
        let reader = UIView(frame: root.bounds)
        root.addSubview(reader)

        let tabBar = UITabBar(frame: CGRect(x: 25, y: 800, width: 450, height: 76))
        tabBar.itemPositioning = .fill
        tabBar.items = ["Regions", "Library", "Map", "Community", "Profile"].map {
            UITabBarItem(title: $0, image: nil, tag: 0)
        }
        root.addSubview(tabBar)
        tabBar.layoutIfNeeded()

        let frame = NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        )
        #expect(frame != nil)
        #expect(frame.map { $0.midX > tabBar.frame.midX } == true)
        #expect(frame.map { $0.midX < tabBar.frame.maxX } == true)
        #expect(frame.map { $0.intersects(tabBar.frame) } == true)

        #expect(NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Nonexistent Tab", in: root, relativeTo: reader
        ) == nil)
    }

    @Test func ignoresHiddenTargetsAndNeverInventsFallbackCoordinates() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let reader = UIView(frame: root.bounds)
        root.addSubview(reader)
        let community = UIControl(frame: CGRect(x: 230, y: 720, width: 70, height: 50))
        community.accessibilityIdentifier = id
        community.isHidden = true
        root.addSubview(community)

        #expect(NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        ) == nil)

        community.isHidden = false
        community.alpha = 0
        #expect(NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        ) == nil)
    }

    @Test func excludesTargetsInsideHiddenContainers() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let reader = UIView(frame: root.bounds)
        root.addSubview(reader)

        let hiddenContainer = UIView(frame: CGRect(x: 0, y: 650, width: 400, height: 70))
        hiddenContainer.isHidden = true
        let hiddenCommunity = UIControl(frame: CGRect(x: 200, y: 5, width: 80, height: 50))
        hiddenCommunity.accessibilityIdentifier = id
        hiddenContainer.addSubview(hiddenCommunity)
        root.addSubview(hiddenContainer)

        let visibleCommunity = UIControl(frame: CGRect(x: 225, y: 735, width: 85, height: 50))
        visibleCommunity.accessibilityLabel = "Community"
        root.addSubview(visibleCommunity)

        #expect(NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        ) == CGRect(x: 225, y: 735, width: 85, height: 50))
    }

    @Test func excludesOffscreenOrInvalidTargets() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let reader = UIView(frame: root.bounds)
        root.addSubview(reader)
        let community = UIControl(frame: CGRect(x: 900, y: 720, width: 70, height: 50))
        community.accessibilityIdentifier = id
        root.addSubview(community)

        #expect(NativeTabTargetGeometry.frame(
            for: id, tabTitle: "Community", in: root, relativeTo: reader
        ) == nil)
    }
}
