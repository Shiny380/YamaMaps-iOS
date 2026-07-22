import Testing
import Foundation
@testable import yama

@MainActor
struct MapLiveLayerApplyTests {
    private func makeGroup(
        groupID: String,
        visible: Bool = true,
        opacity: Double = 0.6,
        avoidOverlap: Bool = false,
        layers: [StyleLayer]? = nil
    ) -> LayerGroup {
        LayerGroup(
            id: groupID,
            label: groupID.capitalized,
            isRaster: false,
            layers: layers ?? [StyleLayer(id: "\(groupID)-layer")],
            visible: visible,
            opacity: opacity,
            avoidOverlap: avoidOverlap
        )
    }

    // MARK: - Select exclusive layer group

    @Test func selectExclusiveLayerGroupSelectsTargetAndHidesOthers() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: false, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: true, avoidOverlap: true),
            "c": makeGroup(groupID: "c", visible: true, avoidOverlap: true)
        ]

        let update = selectExclusiveLayerGroup(
            currentGroups: groups,
            selectedGroupID: "a"
        )

        #expect(update.groups["a"]?.visible == true)
        #expect(update.groups["b"]?.visible == false)
        #expect(update.groups["c"]?.visible == false)
        #expect(update.changedGroupIDs == Set(["a", "b", "c"]))
    }

    @Test func selectExclusiveLayerGroupDoesNotTouchNonOverlapGroups() {
        let groups = [
            "overlap-a": makeGroup(groupID: "overlap-a", visible: false, avoidOverlap: true),
            "overlap-b": makeGroup(groupID: "overlap-b", visible: true, avoidOverlap: true),
            "normal": makeGroup(groupID: "normal", visible: false, avoidOverlap: false)
        ]

        let update = selectExclusiveLayerGroup(
            currentGroups: groups,
            selectedGroupID: "overlap-a"
        )

        #expect(update.groups["overlap-a"]?.visible == true)
        #expect(update.groups["overlap-b"]?.visible == false)
        // Normal group should be completely unchanged
        #expect(update.groups["normal"]?.visible == false)
        #expect(update.changedGroupIDs.contains("normal") == false)
        #expect(update.changedGroupIDs == Set(["overlap-a", "overlap-b"]))
    }

    @Test func selectExclusiveLayerGroupNoOpWhenAlreadySelected() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: false, avoidOverlap: true)
        ]

        let update = selectExclusiveLayerGroup(
            currentGroups: groups,
            selectedGroupID: "a"
        )

        // No changes because a is already visible and b is already hidden
        #expect(update.changedGroupIDs.isEmpty)
    }

    @Test func selectExclusiveLayerGroupNoOverlapGroupsReturnsSameGroups() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: false),
            "b": makeGroup(groupID: "b", visible: false, avoidOverlap: false)
        ]

        let update = selectExclusiveLayerGroup(
            currentGroups: groups,
            selectedGroupID: "a"
        )

        #expect(update.changedGroupIDs.isEmpty)
        #expect(update.groups == groups)
    }

    @Test func selectExclusiveLayerGroupHandlesUnknownSelectedGroupID() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: true)
        ]

        let update = selectExclusiveLayerGroup(
            currentGroups: groups,
            selectedGroupID: "nonexistent"
        )

        // All overlap groups hidden, no selected group visible
        #expect(update.groups["a"]?.visible == false)
        #expect(update.changedGroupIDs == Set(["a"]))
    }

    // MARK: - Normalize exclusive layer groups

    /// Normalize: when multiple overlap groups are visible, only one survives.
    @Test func normalizeExclusiveLayerGroupsHidesExtras() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: true, avoidOverlap: true)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["a", "b"]
        )

        let visibleOverlap = update.groups.values.filter { $0.visible && $0.avoidOverlap }
        #expect(visibleOverlap.count == 1)
    }

    @Test func normalizeExclusiveLayerGroupsKeepsFirstVisibleGroupInSourceOrder() {
        let groups = [
            "second": makeGroup(groupID: "second", visible: true, avoidOverlap: true),
            "first": makeGroup(groupID: "first", visible: true, avoidOverlap: true)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["second", "first"]
        )

        #expect(update.groups["second"]?.visible == true)
        #expect(update.groups["first"]?.visible == false)
    }

    /// Normalize: non-overlap groups untouched.
    @Test func normalizeExclusiveLayerGroupsPreservesNonOverlap() {
        let groups = [
            "overlap-a": makeGroup(groupID: "overlap-a", visible: true, avoidOverlap: true),
            "overlap-b": makeGroup(groupID: "overlap-b", visible: true, avoidOverlap: true),
            "normal": makeGroup(groupID: "normal", visible: true, avoidOverlap: false)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["overlap-a", "overlap-b", "normal"]
        )

        #expect(update.groups["normal"]?.visible == true)
        let overlapVisibles = update.groups.filter { $0.value.avoidOverlap && $0.value.visible }
        #expect(overlapVisibles.count == 1)
    }

    @Test func normalizeExclusiveLayerGroupsNoOpWhenOnlyOneVisible() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: false, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: true, avoidOverlap: true),
            "c": makeGroup(groupID: "c", visible: false, avoidOverlap: true)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["a", "b", "c"]
        )

        #expect(update.changedGroupIDs.isEmpty)
    }

    @Test func normalizeExclusiveLayerGroupsNoOpWhenNoVisibleOverlapGroup() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: false, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: false, avoidOverlap: true)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["a", "b"]
        )

        #expect(update.changedGroupIDs.isEmpty)
    }

    @Test func normalizeExclusiveLayerGroupsNoOpWhenNoOverlapGroupsExist() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: false),
            "b": makeGroup(groupID: "b", visible: true, avoidOverlap: false)
        ]

        let update = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["a", "b"]
        )

        #expect(update.changedGroupIDs.isEmpty)
    }



    // MARK: - Update layer groups

    @Test func updateLayerGroupsAppliesTransformToMatchingGroupID() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: false, opacity: 0.5)
        ]

        let updated = updateLayerGroups(currentGroups: groups, groupID: "a") { group in
            group.updatingVisibility(!group.visible)
        }

        #expect(updated["a"]?.visible == true)
        #expect(updated["a"]?.opacity == 0.5)
    }

    @Test func updateLayerGroupsReturnsOriginalWhenGroupIDNotFound() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: false)
        ]

        let updated = updateLayerGroups(currentGroups: groups, groupID: "nonexistent") { _ in
            makeGroup(groupID: "fallback", visible: true)
        }

        #expect(updated == groups)
        #expect(updated.count == 1)
    }

    @Test func updateLayerGroupsPreservesOtherGroups() {
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, opacity: 1.0),
            "b": makeGroup(groupID: "b", visible: false, opacity: 0.3)
        ]

        let updated = updateLayerGroups(currentGroups: groups, groupID: "a") { group in
            group.updatingVisibility(false)
        }

        #expect(updated["a"]?.visible == false)
        #expect(updated["b"]?.visible == false)
        #expect(updated["b"]?.opacity == 0.3)
    }

    /// Integration test: exclusive selection + normalize interaction.
    @Test func exclusiveLayerWorkflowRoundTrip() {
        // Start with 2 overlap groups both visible (before normalize)
        let groups = [
            "a": makeGroup(groupID: "a", visible: true, avoidOverlap: true),
            "b": makeGroup(groupID: "b", visible: true, avoidOverlap: true)
        ]

        // Step 1: Normalize — only one visible overlap group remains
        let normalized = normalizeExclusiveLayerGroups(
            currentGroups: groups,
            orderedGroupIDs: ["a", "b"]
        )
        let overlapVisibles = normalized.groups.values.filter { $0.visible && $0.avoidOverlap }
        #expect(overlapVisibles.count == 1)

        let visibleID = overlapVisibles.first!.id
        let hiddenID = normalized.groups.values.first { $0.id != visibleID && $0.avoidOverlap }!.id

        // Step 2: User selects the currently hidden group
        let afterSelect = selectExclusiveLayerGroup(
            currentGroups: normalized.groups,
            selectedGroupID: hiddenID
        )
        #expect(afterSelect.groups[visibleID]?.visible == false)
        #expect(afterSelect.groups[hiddenID]?.visible == true)
    }
}
