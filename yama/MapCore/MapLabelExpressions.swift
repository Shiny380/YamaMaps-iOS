import Foundation

/** The map's label-script preference; English denotes the Latin-script tile field. */
enum MapLabelDisplayMode: String, CaseIterable, Identifiable {
    case nativeEnglish
    case englishNative
    case nativeOnly
    case englishOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nativeEnglish: "Native + English"
        case .englishNative: "English + Native"
        case .nativeOnly: "Native only"
        case .englishOnly: "English only"
        }
    }
}

struct MapLabelLayerUpdate {
    let layerID: String
    let textField: [Any]
    let namingBlocks: Int
}

struct MapLabelStyleUpdates {
    let layers: [MapLabelLayerUpdate]
    let skippedLayerIDs: [String]
}

struct MapLabelExpressionUpdate {
    let expression: [Any]
    let namingBlocks: Int
    let unsupported: Bool
}

/**
 * Reads only metadata-marked symbol layers. Always transforms the original style,
 * never an expression already changed by another label mode.
 */
func mapLabelStyleUpdates(
    originalStyleJSON: String,
    mode: MapLabelDisplayMode
) -> MapLabelStyleUpdates? {
    guard let data = originalStyleJSON.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let layers = root["layers"] as? [[String: Any]] else {
        return nil
    }

    var updates: [MapLabelLayerUpdate] = []
    var skipped: [String] = []

    for layer in layers {
        guard let metadata = layer["metadata"] as? [String: Any],
              metadata["yama:localizable"] as? Bool == true,
              let layerID = layer["id"] as? String, !layerID.isEmpty else {
            continue
        }

        guard layer["type"] as? String == "symbol",
              let layout = layer["layout"] as? [String: Any],
              let originalText = layout["text-field"] as? [Any] else {
            skipped.append(layerID)
            continue
        }

        let update = transformMapLabelExpression(originalText, mode: mode)
        if update.unsupported || update.namingBlocks == 0 {
            skipped.append(layerID)
        } else {
            updates.append(MapLabelLayerUpdate(
                layerID: layerID,
                textField: update.expression,
                namingBlocks: update.namingBlocks
            ))
        }
    }

    return MapLabelStyleUpdates(layers: updates, skippedLayerIDs: skipped)
}

/**
 * Conservatively matches the known [let, native, ..., latin, ..., case] pattern.
 * Unknown naming blocks invalidate the entire layer instead of partially modifying it.
 * The final fallback expression is preserved verbatim (e.g. route_1_name).
 */
func transformMapLabelExpression(
    _ expression: [Any],
    mode: MapLabelDisplayMode
) -> MapLabelExpressionUpdate {
    var matches = 0
    var unsupported = false

    func visit(_ value: Any) -> Any {
        if let node = value as? [Any] {
            guard let op = node.first as? String else { return node.map(visit) }
            if op == "literal" { return node }

            if isNativeLatinCandidate(node) {
                guard isKnownNativeLatinBlock(node),
                      let selection = node[5] as? [Any] else {
                    unsupported = true
                    return node
                }
                var modified = node
                modified[5] = mapNameSelection(mode: mode, fallback: selection[7])
                matches += 1
                return modified
            }

            var modified = node
            for index in 1..<node.count {
                modified[index] = visit(node[index])
            }
            return modified
        }

        if let object = value as? [String: Any] {
            return object.mapValues(visit)
        }
        return value
    }

    let transformed = visit(expression) as? [Any] ?? expression
    if unsupported {
        return MapLabelExpressionUpdate(
            expression: expression, namingBlocks: 0, unsupported: true
        )
    }

    return MapLabelExpressionUpdate(
        expression: transformed, namingBlocks: matches, unsupported: false
    )
}

private func isNativeLatinCandidate(_ node: [Any]) -> Bool {
    guard node.count >= 5, node[0] as? String == "let",
          let first = node[1] as? String, let second = node[3] as? String else {
        return false
    }
    return Set([first, second]) == Set(["native", "latin"])
}

private func isKnownNativeLatinBlock(_ node: [Any]) -> Bool {
    guard node.count == 6,
          node[1] as? String == "native",
          node[3] as? String == "latin",
          isSimpleNameBinding(node[2]),
          isSimpleNameBinding(node[4]),
          let selection = node[5] as? [Any],
          selection.count == 8,
          selection[0] as? String == "case" else {
        return false
    }

    let nativeExists = nonEmpty("native")
    let latinExists = nonEmpty("latin")
    return sameJSON(selection[1], ["all", nativeExists, latinExists]) &&
        sameJSON(selection[2], ["concat", variable("native"), "\n", variable("latin")]) &&
        sameJSON(selection[3], nativeExists) &&
        sameJSON(selection[4], variable("native")) &&
        sameJSON(selection[5], latinExists) &&
        sameJSON(selection[6], variable("latin"))
}

private func isSimpleNameBinding(_ value: Any) -> Bool {
    guard let binding = value as? [Any], binding.count == 3,
          binding[0] as? String == "coalesce",
          binding[2] as? String == "",
          let getter = binding[1] as? [Any], getter.count == 2,
          getter[0] as? String == "get",
          let field = getter[1] as? String, !field.isEmpty else {
        return false
    }
    return true
}

private func sameJSON(_ lhs: Any, _ rhs: Any) -> Bool {
    // Foundation array equality recursively compares the JSON array contents.
    guard let left = lhs as? [Any], let right = rhs as? [Any] else {
        return false
    }
    return NSArray(array: left).isEqual(to: right)
}

private func variable(_ name: String) -> [Any] { ["var", name] }
private func nonEmpty(_ name: String) -> [Any] { ["!=", variable(name), ""] }

private func mapNameSelection(mode: MapLabelDisplayMode, fallback: Any) -> [Any] {
    let first = mode == .englishNative || mode == .englishOnly ? "latin" : "native"
    let second = first == "latin" ? "native" : "latin"

    var result: [Any] = ["case"]
    if mode == .nativeEnglish || mode == .englishNative {
        result.append(["all", nonEmpty(first), nonEmpty(second)])
        result.append(["concat", variable(first), "\n", variable(second)])
    }
    result.append(contentsOf: [
        nonEmpty(first), variable(first),
        nonEmpty(second), variable(second),
        fallback
    ])
    return result
}
