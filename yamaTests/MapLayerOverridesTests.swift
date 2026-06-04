import Testing
import Foundation
@testable import yama

@MainActor
struct MapLayerOverridesTests {
    private func makeGroup(
        groupID: String,
        visible: Bool = true,
        opacity: Double = 0.6,
        avoidOverlap: Bool = false
    ) -> LayerGroup {
        LayerGroup(
            id: groupID,
            label: groupID.capitalized,
            isRaster: false,
            layers: [StyleLayer(id: "\(groupID)-layer")],
            visible: visible,
            opacity: opacity,
            avoidOverlap: avoidOverlap
        )
    }

    // MARK: - mergeLayerGroupOverrides

    @Test func mergeOverridesAppliesVisibilityAndOpacity() {
        let parsed = [
            "roads": makeGroup(groupID: "roads", visible: true, opacity: 0.6)
        ]
        let overrides: [String: LayerGroupOverride] = [
            "roads": LayerGroupOverride(visible: false, opacity: 0.3)
        ]

        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: parsed,
            overrides: overrides
        )

        #expect(merged["roads"]?.visible == false)
        #expect(merged["roads"]?.opacity == 0.3)
        #expect(merged["roads"]?.label == "Roads")
        #expect(merged["roads"]?.layers.count == 1)
    }

    @Test func mergeOverridesPreservesFieldsNotOverridden() {
        let parsed = [
            "roads": makeGroup(groupID: "roads", visible: true, opacity: 0.6)
        ]
        let overrides: [String: LayerGroupOverride] = [
            "roads": LayerGroupOverride(visible: false, opacity: nil)
        ]

        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: parsed,
            overrides: overrides
        )

        #expect(merged["roads"]?.visible == false)
        #expect(merged["roads"]?.opacity == 0.6)
    }

    @Test func mergeOverridesIgnoresNonexistentGroupIDs() {
        let parsed = [
            "roads": makeGroup(groupID: "roads", visible: true, opacity: 1.0)
        ]
        let overrides: [String: LayerGroupOverride] = [
            "nonexistent": LayerGroupOverride(visible: false, opacity: 0.1)
        ]

        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: parsed,
            overrides: overrides
        )

        #expect(merged["roads"]?.visible == true)
        #expect(merged["roads"]?.opacity == 1.0)
        #expect(merged.count == 1)
    }

    @Test func mergeOverridesReturnsParsedGroupsWhenOverridesEmpty() {
        let parsed = [
            "roads": makeGroup(groupID: "roads", visible: false, opacity: 0.5)
        ]
        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: parsed,
            overrides: [:]
        )

        #expect(merged == parsed)
    }

    @Test func mergeOverridesReturnsParsedGroupsWhenParsedGroupsEmpty() {
        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: [:],
            overrides: [
                "roads": LayerGroupOverride(visible: false, opacity: 0.1)
            ]
        )

        #expect(merged.isEmpty)
    }

    @Test func mergeOverridesMergesMultipleGroups() {
        let parsed = [
            "a": makeGroup(groupID: "a", visible: true, opacity: 1.0),
            "b": makeGroup(groupID: "b", visible: true, opacity: 0.8),
            "c": makeGroup(groupID: "c", visible: false, opacity: 0.5)
        ]
        let overrides: [String: LayerGroupOverride] = [
            "a": LayerGroupOverride(visible: nil, opacity: 0.3),
            "b": LayerGroupOverride(visible: false, opacity: nil)
        ]

        let merged = mergeLayerGroupOverrides(
            parsedLayerGroups: parsed,
            overrides: overrides
        )

        #expect(merged["a"]?.visible == true)
        #expect(merged["a"]?.opacity == 0.3)
        #expect(merged["b"]?.visible == false)
        #expect(merged["b"]?.opacity == 0.8)
        #expect(merged["c"]?.visible == false)
        #expect(merged["c"]?.opacity == 0.5)
    }

    // MARK: - LayerGroupOverride Codable

    @Test func layerGroupOverrideRoundTripsAsJSON() throws {
        let override = LayerGroupOverride(visible: false, opacity: 0.25)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(override)
        let decoded = try decoder.decode(LayerGroupOverride.self, from: data)

        #expect(decoded == override)
    }

    @Test func layerGroupOverrideRoundTripsPartialFieldsAsJSON() throws {
        let override = LayerGroupOverride(visible: true, opacity: nil)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(override)
        let decoded = try decoder.decode(LayerGroupOverride.self, from: data)

        #expect(decoded.visible == true)
        #expect(decoded.opacity == nil)
    }
}
