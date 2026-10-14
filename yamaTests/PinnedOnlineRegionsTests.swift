import Foundation
import Testing
@testable import yama

struct PinnedOnlineRegionsTests {
    private func region(
        _ id: String, _ name: String, available: Bool = true, children: [NavRegion] = []
    ) -> NavRegion {
        NavRegion(
            id: id, name: name, bounds: nil, available: available,
            subRegions: children, availableStyleIDs: [],
            defaultStyleID: nil, info: nil
        )
    }

    @Test func pinsParentsWithoutIDsAndLeavesByID() throws {
        let leaf = region("hakuba-id", "Hakuba")
        let parent = region("", "Nagano", children: [leaf])
        let providers = [MapRegionProvider(id: "japan", name: "Japan", navRegions: [parent])]

        let parentPin = try #require(makeOnlineRegionPin(for: parent, in: providers))
        let leafPin = try #require(makeOnlineRegionPin(for: leaf, in: providers))
        #expect(parentPin.pathNames == ["Nagano"])
        #expect(parentPin.regionID.isEmpty)
        #expect(leafPin.pathNames == ["Nagano", "Hakuba"])
        #expect(leafPin.regionID == "hakuba-id")
        #expect(resolveOnlineRegionPin(parentPin, in: providers)?.region == parent)
        #expect(resolveOnlineRegionPin(leafPin, in: providers)?.region == leaf)
    }

    @Test func unavailableRegionsCannotBePinnedButSavedPinsCanStillResolve() {
        let unavailable = region("future", "Coming soon", available: false)
        let unavailableParent = region("", "Parent", available: false, children: [region("leaf", "Leaf")])
        let providers = [MapRegionProvider(
            id: "japan", name: "Japan", navRegions: [unavailable, unavailableParent]
        )]

        #expect(makeOnlineRegionPin(for: unavailable, in: providers) == nil)
        #expect(makeOnlineRegionPin(for: unavailableParent, in: providers) == nil)
        let oldPin = PinnedOnlineRegion(providerID: "japan", pathNames: ["Coming soon"], regionID: "future")
        #expect(resolveOnlineRegionPin(oldPin, in: providers)?.region == unavailable)
    }

    @Test func identicalNamesAcrossProvidersRemainDistinct() {
        let node = region("", "Nagano")
        let providers = [
            MapRegionProvider(id: "one", name: "Provider One", navRegions: [node]),
            MapRegionProvider(id: "two", name: "Provider Two", navRegions: [node])
        ]
        let pin = makeOnlineRegionPin(for: node, in: providers, providerID: "two")
        #expect(pin?.providerID == "two")
    }

    @Test func maintainsOrderAndTogglesWithoutDuplicates() {
        let first = PinnedOnlineRegion(providerID: "jp", pathNames: ["Nagano"], regionID: "")
        let second = PinnedOnlineRegion(providerID: "jp", pathNames: ["Nagano", "Hakuba"], regionID: "hakuba")
        let pins = toggleOnlineRegionPin(second, in: toggleOnlineRegionPin(first, in: []))
        #expect(pins == [first, second])
        #expect(toggleOnlineRegionPin(first, in: pins) == [second])
    }

    @Test func reordersPinsWithNativeListMoveSemantics() {
        let a = PinnedOnlineRegion(providerID: "jp", pathNames: ["A"], regionID: "")
        let b = PinnedOnlineRegion(providerID: "jp", pathNames: ["B"], regionID: "")
        let c = PinnedOnlineRegion(providerID: "jp", pathNames: ["C"], regionID: "")
        let pins = [a, b, c]

        #expect(moveOnlineRegionPins(pins, fromOffsets: IndexSet(integer: 0), toOffset: 3) == [b, c, a])
        #expect(moveOnlineRegionPins(pins, fromOffsets: IndexSet(integer: 2), toOffset: 0) == [c, a, b])
        #expect(moveOnlineRegionPins(pins, fromOffsets: IndexSet(integer: 1), toOffset: 1) == pins)
        #expect(moveOnlineRegionPins(pins, fromOffsets: IndexSet(integer: 9), toOffset: 0) == pins)
        #expect(moveOnlineRegionPins(pins, fromOffsets: IndexSet(integer: 0), toOffset: 9) == pins)
    }

    @Test func reorderPreservesUnresolvedPinsFromOutdatedCache() {
        let a = PinnedOnlineRegion(providerID: "jp", pathNames: ["A"], regionID: "")
        let missing = PinnedOnlineRegion(providerID: "old", pathNames: ["Removed"], regionID: "")
        let b = PinnedOnlineRegion(providerID: "jp", pathNames: ["B"], regionID: "")
        let providers = [MapRegionProvider(id: "jp", name: "Japan", navRegions: [
            region("", "A"), region("", "B")
        ])]
        let saved = [a, missing, b]

        #expect(moveVisibleOnlineRegionPins(
            saved, providers: providers, fromOffsets: IndexSet(integer: 0), toOffset: 2
        ) == [b, missing, a])
        #expect(moveVisibleOnlineRegionPins(
            saved, providers: providers, fromOffsets: IndexSet(integer: 0), toOffset: 9
        ) == saved)
        #expect(moveVisibleOnlineRegionPins(
            saved, providers: [], fromOffsets: IndexSet(integer: 0), toOffset: 2
        ) == saved)
    }

    @Test func deletingFromVisibleListPreservesUnresolvedCachedPins() {
        let a = PinnedOnlineRegion(providerID: "jp", pathNames: ["A"], regionID: "")
        let missing = PinnedOnlineRegion(providerID: "removed", pathNames: ["Missing"], regionID: "")
        let b = PinnedOnlineRegion(providerID: "jp", pathNames: ["B"], regionID: "")
        let providers = [MapRegionProvider(id: "jp", name: "Japan", navRegions: [
            region("", "A"), region("", "B")
        ])]
        let saved = [a, missing, b]

        #expect(removeVisibleOnlineRegionPins(
            saved, providers: providers, atOffsets: IndexSet(integer: 1)
        ) == [a, missing])
        #expect(removeVisibleOnlineRegionPins(
            saved, providers: providers, atOffsets: IndexSet(integer: 0)
        ) == [missing, b])
        #expect(removeVisibleOnlineRegionPins(
            saved, providers: providers, atOffsets: IndexSet(integer: 5)
        ) == saved)
    }

    @Test func reconciliationRemovesMissingPinsAndUpdatesMovedLeaf() {
        let parent = region("", "Nagano", children: [region("hakuba", "Hakuba")])
        let providers = [MapRegionProvider(id: "japan", name: "Japan", navRegions: [parent])]
        let old = PinnedOnlineRegion(providerID: "japan", pathNames: ["Nagano", "Hakuba"], regionID: "hakuba")
        let missing = PinnedOnlineRegion(providerID: "missing", pathNames: ["Mystery"], regionID: "")
        #expect(reconcileOnlineRegionPins([old, old, missing], with: providers) == [old])

        let moved = [MapRegionProvider(
            id: "japan", name: "Japan",
            navRegions: [region("", "Hokkaido", children: [region("hakuba", "Hakuba")])]
        )]
        #expect(reconcileOnlineRegionPins([old], with: moved).first?.pathNames == ["Hokkaido", "Hakuba"])
        #expect(reconcileOnlineRegionPins([old], with: []).isEmpty)
    }
}
