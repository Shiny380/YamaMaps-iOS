import Foundation
import Testing
@testable import yama

struct MapLabelExpressionsTests {
    private let expectedLayers = [
        "basic": 7,
        "terrain": 24,
        "mapbox-terrain": 24,
        "satellite": 13
    ]
    private let expectedNamingBlocks = [
        "basic": 7,
        "terrain": 25,
        "mapbox-terrain": 25,
        "satellite": 13
    ]

    @Test func everyBackendTemplateExpressionIsRecognisedInAllModes() throws {
        // Snapshots of opted-in layers from MapApp-Server/improve/i18n.
        for (name, layerCount) in expectedLayers {
            let original = try fixture(name)
            for mode in MapLabelDisplayMode.allCases {
                let output = try #require(mapLabelStyleUpdates(
                    originalStyleJSON: original,
                    mode: mode
                ))
                #expect(output.layers.count == layerCount, "\(name), \(mode)")
                #expect(output.layers.map(\.namingBlocks).reduce(0, +) ==
                        expectedNamingBlocks[name], "\(name), \(mode)")
                #expect(output.skippedLayerIDs.isEmpty, "\(name), \(mode)")
            }
        }
    }

    @Test func allUpdatedLabelExpressionsAreValidJSONForNativeBridge() throws {
        for name in ["basic", "terrain", "mapbox-terrain", "satellite"] {
            let originalJSON = try fixture(name)
            let data = try #require(originalJSON.data(using: .utf8))
            let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let originalLayers = try #require(root["layers"] as? [[String: Any]])

            for mode in MapLabelDisplayMode.allCases {
                let updates = try #require(mapLabelStyleUpdates(
                    originalStyleJSON: originalJSON, mode: mode
                ))
                for update in updates.layers {
                    // The native bridge accepts JSON array expressions, not NSExpression.
                    let data = try JSONSerialization.data(withJSONObject: update.textField)
                    let roundTrip = try #require(
                        JSONSerialization.jsonObject(with: data) as? [Any]
                    )
                    #expect(try json(roundTrip) == json(update.textField))

                    if mode == .nativeEnglish {
                        let original = try #require(originalLayers.first {
                            $0["id"] as? String == update.layerID
                        })
                        let layout = try #require(original["layout"] as? [String: Any])
                        let textField = try #require(layout["text-field"] as? [Any])
                        // Reverting from any custom mode exactly restores the style.
                        #expect(try json(roundTrip) == json(textField))
                    }
                }
            }
        }
    }

    @Test func orderAndEmptyFieldFallbacksWorkForAllFourModes() throws {
        let source = try textField("basic", layerID: "poi_label")
        let names = [
            "name:nonlatin": "白馬岳",
            "name:latin": "Mount Shirouma",
            "name": "Original"
        ]
        let expected: [(MapLabelDisplayMode, String)] = [
            (.nativeEnglish, "白馬岳\nMount Shirouma"),
            (.englishNative, "Mount Shirouma\n白馬岳"),
            (.nativeOnly, "白馬岳"),
            (.englishOnly, "Mount Shirouma")
        ]

        for (mode, combined) in expected {
            let changed = transformMapLabelExpression(source, mode: mode)
            #expect(changed.namingBlocks == 1)
            #expect(!changed.unsupported)
            #expect(evaluate(changed.expression, properties: names) as? String == combined)

            let onlyNative = ["name:nonlatin": "白馬岳", "name": "Original"]
            let onlyEnglish = ["name:latin": "Mount Shirouma", "name": "Original"]
            let neither = ["name": "Original"]
            let bothEmpty = [
                "name:nonlatin": "", "name:latin": "", "name": "Original"
            ]
            #expect(evaluate(changed.expression, properties: onlyNative) as? String == "白馬岳")
            #expect(evaluate(changed.expression, properties: onlyEnglish) as? String == "Mount Shirouma")
            #expect(evaluate(changed.expression, properties: neither) as? String == "Original")
            #expect(evaluate(changed.expression, properties: bothEmpty) as? String == "Original")
        }
    }

    @Test func hikingTrailAndRouteFallbackAreIndependentlyLocalised() throws {
        let trail = try textField("terrain", layerID: "hiking-label")
        let values = [
            "name:nonlatin": "登山道",
            "name:latin": "Trail",
            "route_1_name:nonlatin": "ルート",
            "route_1_name:latin": "Route",
            "route_1_ref": "R12"
        ]

        for mode in MapLabelDisplayMode.allCases {
            let changed = transformMapLabelExpression(trail, mode: mode)
            #expect(changed.namingBlocks == 2)
            #expect(!changed.unsupported)
            let expected: String
            switch mode {
            case .nativeEnglish: expected = "登山道\nTrail"
            case .englishNative: expected = "Trail\n登山道"
            case .nativeOnly: expected = "登山道"
            case .englishOnly: expected = "Trail"
            }
            #expect(evaluate(changed.expression, properties: values) as? String == expected)
            #expect(evaluate(changed.expression, properties: ["route_1_ref": "R12"]) as? String == "R12")

            // The separate route label follows the SAME mode as the trail name.
            var onlyRoute = values
            onlyRoute.removeValue(forKey: "name:nonlatin")
            onlyRoute.removeValue(forKey: "name:latin")
            let expectedRoute: String
            switch mode {
            case .nativeEnglish: expectedRoute = "ルート\nRoute"
            case .englishNative: expectedRoute = "Route\nルート"
            case .nativeOnly: expectedRoute = "ルート"
            case .englishOnly: expectedRoute = "Route"
            }
            #expect(evaluate(changed.expression, properties: onlyRoute) as? String ==
                    expectedRoute)

            // Either script remains usable if the preferred script is absent.
            #expect(evaluate(changed.expression, properties: [
                "route_1_name:nonlatin": "ルート"
            ]) as? String == "ルート")
            #expect(evaluate(changed.expression, properties: [
                "route_1_name:latin": "Route"
            ]) as? String == "Route")
            // Preserve the route-specific fallback and outer reference fallback.
            #expect(evaluate(changed.expression, properties: [
                "route_1_name": "Generic route"
            ]) as? String == "Generic route")
        }
    }

    @Test func mountainPeakFormattingAndSkiFallbacksArePreserved() throws {
        for style in ["terrain", "mapbox-terrain", "satellite"] {
            let peak = try textField(style, layerID: "mountain_peak_1")
            let before = try json(peak)
            let updated = transformMapLabelExpression(peak, mode: .englishOnly)
            #expect(updated.namingBlocks == 1)
            #expect(try json(peak) == before) // no source mutation
            // The name is the 3rd array element; all outer formatting is unchanged.
            #expect(try json(Array(peak.dropFirst(3))) ==
                    json(Array(updated.expression.dropFirst(3))))
            #expect(try json(updated.expression).contains("ele"))

            for (layerID, fallbackKey) in [
                ("skiing-piste-labels", "piste:name"),
                ("skiing-lift-labels", "aerialway:name")
            ] {
                let source = try textField(style, layerID: layerID)
                let converted = transformMapLabelExpression(source, mode: .nativeOnly)
                #expect(converted.namingBlocks == 1)
                #expect(evaluate(converted.expression,
                    properties: [fallbackKey: "Test fallback"]) as? String == "Test fallback")
            }
        }
    }

    @Test func unknownNestedExpressionSkipsWholeLayerWithoutPartialChanges() throws {
        let hiking = try textField("terrain", layerID: "hiking-label")
        var modified = hiking
        var routeExpression = try #require(modified[4] as? [Any])
        routeExpression[5] = ["var", "latin"]
        modified[4] = routeExpression

        let update = transformMapLabelExpression(modified, mode: .englishOnly)
        #expect(update.unsupported)
        #expect(update.namingBlocks == 0)
        #expect(try json(update.expression) == json(modified))
    }

    @Test func repeatedModeChangesNeverAccumulateFormatting() throws {
        let original = try textField("basic", layerID: "poi_label")
        let first = transformMapLabelExpression(original, mode: .nativeEnglish)
        let reversed = transformMapLabelExpression(original, mode: .englishNative)
        let final = transformMapLabelExpression(original, mode: .nativeEnglish)
        #expect(try json(first.expression) == json(final.expression))
        #expect(try json(final.expression) == json(original))
        #expect(try json(reversed.expression) != json(original))
    }

    @Test func explicitMetadataIsRequiredAndLayerIDsAreNotHardcoded() throws {
        let source = try textField("basic", layerID: "poi_label")
        let layer: [String: Any] = [
            "id": "renamed-test-label",
            "type": "symbol",
            "metadata": [
                "mapbox:group": "untouched",
                "yama:localizable": true
            ],
            "layout": ["text-field": source]
        ]
        let original = try json(["layers": [layer]])
        let updated = try #require(mapLabelStyleUpdates(
            originalStyleJSON: original, mode: .englishOnly
        ))
        #expect(updated.layers.map(\.layerID) == ["renamed-test-label"])

        var unmarked = layer
        unmarked["metadata"] = ["mapbox:group": "untouched"]
        let legacy = try #require(mapLabelStyleUpdates(
            originalStyleJSON: json(["layers": [unmarked]]),
            mode: .englishOnly
        ))
        #expect(legacy.layers.isEmpty)
        #expect(legacy.skippedLayerIDs.isEmpty)

        unmarked["metadata"] = ["yama:localizable": "true"]
        let stringMarker = try #require(mapLabelStyleUpdates(
            originalStyleJSON: json(["layers": [unmarked]]),
            mode: .englishOnly
        ))
        #expect(stringMarker.layers.isEmpty)
        #expect(stringMarker.skippedLayerIDs.isEmpty)
    }

    @Test func invalidAndUnsupportedExpressionsStayUnchanged() throws {
        #expect(mapLabelStyleUpdates(originalStyleJSON: "not json", mode: .englishOnly) == nil)
        let source = try textField("basic", layerID: "poi_label")
        var unknown = source
        unknown[5] = ["concat", ["var", "latin"]]
        let result = transformMapLabelExpression(unknown, mode: .englishOnly)
        #expect(result.unsupported)
        #expect(try json(result.expression) == json(unknown))

        let literal: [Any] = ["literal", ["let", "native", ["get", "a"], "latin", ["get", "b"]]]
        let unchanged = transformMapLabelExpression(literal, mode: .englishOnly)
        #expect(unchanged.namingBlocks == 0)
        #expect(try json(unchanged.expression) == json(literal))
    }

    private func fixture(_ name: String) throws -> String {
        let bundle = Bundle(for: MapLabelStyleFixturesBundleAnchor.self)
        let url = try #require(
            bundle.url(forResource: name, withExtension: "json", subdirectory: "MapLabelStyles")
                ?? bundle.url(forResource: name, withExtension: "json")
        )
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func textField(_ name: String, layerID: String) throws -> [Any] {
        let data = try #require(fixture(name).data(using: .utf8))
        let root = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let layers = try #require(root["layers"] as? [[String: Any]])
        let layer = try #require(layers.first { $0["id"] as? String == layerID })
        let layout = try #require(layer["layout"] as? [String: Any])
        return try #require(layout["text-field"] as? [Any])
    }

    private func json(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// A small evaluator for verifying text selection without accessing MapLibre's renderer.
    private func evaluate(
        _ expression: Any,
        properties: [String: String],
        variables: [String: Any] = [:]
    ) -> Any? {
        guard let node = expression as? [Any], let op = node.first as? String else {
            return expression
        }
        switch op {
        case "get":
            guard let key = node[1] as? String else { return nil }
            return properties[key]
        case "var":
            guard let key = node[1] as? String else { return nil }
            return variables[key]
        case "coalesce":
            for arg in node.dropFirst() {
                if let result = evaluate(arg, properties: properties, variables: variables) {
                    return result
                }
            }
            return nil
        case "!=":
            let left = evaluate(node[1], properties: properties, variables: variables) as? String
            let right = evaluate(node[2], properties: properties, variables: variables) as? String
            return left != right
        case "all":
            return node.dropFirst().allSatisfy {
                evaluate($0, properties: properties, variables: variables) as? Bool == true
            }
        case "concat":
            return node.dropFirst().map {
                evaluate($0, properties: properties, variables: variables) as? String ?? ""
            }.joined()
        case "case":
            var i = 1
            while i + 1 < node.count {
                if evaluate(node[i], properties: properties, variables: variables) as? Bool == true {
                    return evaluate(node[i + 1], properties: properties, variables: variables)
                }
                i += 2
            }
            return evaluate(node[node.count - 1], properties: properties, variables: variables)
        case "let":
            var vars = variables
            var i = 1
            while i + 1 < node.count - 1 {
                if let name = node[i] as? String {
                    vars[name] = evaluate(node[i + 1], properties: properties, variables: vars)
                }
                i += 2
            }
            return evaluate(node[node.count - 1], properties: properties, variables: vars)
        default:
            return nil
        }
    }
}

private final class MapLabelStyleFixturesBundleAnchor {}
