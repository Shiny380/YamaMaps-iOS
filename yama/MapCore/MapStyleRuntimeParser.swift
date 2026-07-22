import Foundation

enum StyleRuntimeParserError: Error, Equatable {
    case rasterSourceHasMultipleLayers(sourceID: String)
}

func parseStyleRuntime(styleJSON: String) throws -> (tileSources: [String: TileSource], layerGroups: [String: LayerGroup], layerGroupOrder: [String]) {
    guard let data = styleJSON.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return ([:], [:], [])
    }

    let definitions = parseLayerGroupDefinitions(root: root, styleJSON: styleJSON)
    var groups = buildInitialLayerGroups(definitions: definitions)
    var sources = parseInitialTileSources(root: root)
    let styleLayers = root["layers"] as? [[String: Any]] ?? []

    for layer in styleLayers {
        guard let layerID = layer["id"] as? String,
              let sourceID = layer["source"] as? String,
              var source = sources[sourceID] else {
            continue
        }

        let matchingGroupIDs = definitions.orderedIDs.compactMap { groupID in
            definitions.byID[groupID]?.layerIDs.contains(layerID) == true ? groupID : nil
        }
        guard !matchingGroupIDs.isEmpty else {
            continue
        }

        if source.isRaster && !source.layers.isEmpty {
            throw StyleRuntimeParserError.rasterSourceHasMultipleLayers(sourceID: sourceID)
        }

        source = TileSource(
            id: source.id,
            label: source.label,
            type: source.type,
            isRaster: source.isRaster,
            layers: source.layers + [StyleLayer(id: layerID)],
            legend: source.legend,
            provider: source.provider
        )
        sources[sourceID] = source

        let visibility = ((layer["layout"] as? [String: Any])?["visibility"] as? String) ?? "visible"
        let opacity = resolveRasterOpacity((layer["paint"] as? [String: Any])) ?? 0.6

        for groupID in matchingGroupIDs {
            guard let group = groups[groupID] else {
                continue
            }
            groups[groupID] = LayerGroup(
                id: group.id,
                label: group.label,
                isRaster: source.isRaster,
                layers: group.layers + [StyleLayer(id: layerID)],
                visible: visibility == "visible",
                opacity: opacity,
                avoidOverlap: group.avoidOverlap
            )
        }
    }

    let retainedSources = sources.filter { _, source in
        !source.layers.isEmpty || source.type == "raster-dem"
    }
    let retainedGroups = groups.filter { !$0.value.layers.isEmpty }
    let retainedGroupOrder = definitions.orderedIDs.filter { retainedGroups[$0] != nil }
    return (retainedSources, retainedGroups, retainedGroupOrder)
}

func parseStyleLayerGroups(styleJSON: String) -> [String: LayerGroup] {
    (try? parseStyleRuntime(styleJSON: styleJSON).layerGroups) ?? [:]
}

private struct LayerGroupDefinition {
    let label: String
    let layerIDs: [String]
    let avoidOverlap: Bool
}

private struct LayerGroupDefinitions {
    let byID: [String: LayerGroupDefinition]
    let orderedIDs: [String]
}

func parseStyleLayerGroupOrder(styleJSON: String) -> [String] {
    orderedKeysInNamedObject("layer-groups", json: styleJSON)
}

private func parseLayerGroupDefinitions(root: [String: Any], styleJSON: String) -> LayerGroupDefinitions {
    guard let groupJSONByID = root["layer-groups"] as? [String: Any] else {
        return LayerGroupDefinitions(byID: [:], orderedIDs: [])
    }

    let orderedIDs = parseStyleLayerGroupOrder(styleJSON: styleJSON)
    let definitionsByID = groupJSONByID.reduce(into: [String: LayerGroupDefinition]()) { partial, entry in
        guard let group = entry.value as? [String: Any],
              let label = group["label"] as? String,
              let rawLayerIDs = group["layers"] as? [String] else {
            return
        }

        partial[entry.key] = LayerGroupDefinition(
            label: label,
            layerIDs: rawLayerIDs,
            avoidOverlap: (group["avoid_overlap"] as? Bool) ?? false
        )
    }

    let retainedOrderedIDs = orderedIDs.filter { definitionsByID[$0] != nil }
    let unorderedRemainder = definitionsByID.keys.filter { !retainedOrderedIDs.contains($0) }
    return LayerGroupDefinitions(
        byID: definitionsByID,
        orderedIDs: retainedOrderedIDs + unorderedRemainder
    )
}

private func orderedKeysInNamedObject(_ objectName: String, json: String) -> [String] {
    let scanner = JSONKeyOrderScanner(text: json)
    return scanner.orderedKeys(inObjectNamed: objectName)
}

private struct JSONKeyOrderScanner {
    private let characters: [Character]

    init(text: String) {
        characters = Array(text)
    }

    func orderedKeys(inObjectNamed objectName: String) -> [String] {
        var index = 0
        guard consumeObjectStart(&index) else {
            return []
        }

        while true {
            skipWhitespace(&index)
            if consumeObjectEnd(&index) {
                return []
            }
            guard let key = parseString(&index) else {
                return []
            }
            skipWhitespace(&index)
            guard consumeColon(&index) else {
                return []
            }
            skipWhitespace(&index)

            if key == objectName {
                return parseImmediateObjectKeys(&index)
            }

            guard skipValue(&index) else {
                return []
            }
            skipWhitespace(&index)
            if consumeComma(&index) {
                continue
            }
            if consumeObjectEnd(&index) {
                return []
            }
            return []
        }
    }

    private func parseImmediateObjectKeys(_ index: inout Int) -> [String] {
        guard consumeObjectStart(&index) else {
            return []
        }

        var keys: [String] = []
        while true {
            skipWhitespace(&index)
            if consumeObjectEnd(&index) {
                return keys
            }
            guard let key = parseString(&index) else {
                return []
            }
            keys.append(key)
            skipWhitespace(&index)
            guard consumeColon(&index) else {
                return []
            }
            skipWhitespace(&index)
            guard skipValue(&index) else {
                return []
            }
            skipWhitespace(&index)
            if consumeComma(&index) {
                continue
            }
            if consumeObjectEnd(&index) {
                return keys
            }
            return []
        }
    }

    private func skipValue(_ index: inout Int) -> Bool {
        skipWhitespace(&index)
        guard index < characters.count else {
            return false
        }

        switch characters[index] {
        case "{":
            index += 1
            while true {
                skipWhitespace(&index)
                if consumeObjectEnd(&index) {
                    return true
                }
                guard parseString(&index) != nil else {
                    return false
                }
                skipWhitespace(&index)
                guard consumeColon(&index) else {
                    return false
                }
                guard skipValue(&index) else {
                    return false
                }
                skipWhitespace(&index)
                if consumeComma(&index) {
                    continue
                }
                if consumeObjectEnd(&index) {
                    return true
                }
                return false
            }
        case "[":
            index += 1
            while true {
                skipWhitespace(&index)
                if consumeArrayEnd(&index) {
                    return true
                }
                guard skipValue(&index) else {
                    return false
                }
                skipWhitespace(&index)
                if consumeComma(&index) {
                    continue
                }
                if consumeArrayEnd(&index) {
                    return true
                }
                return false
            }
        case "\"":
            return parseString(&index) != nil
        default:
            while index < characters.count,
                  ![",", "}", "]"].contains(characters[index]),
                  !characters[index].isWhitespace {
                index += 1
            }
            return true
        }
    }

    private func parseString(_ index: inout Int) -> String? {
        guard index < characters.count, characters[index] == "\"" else {
            return nil
        }
        index += 1

        var value = ""
        while index < characters.count {
            let character = characters[index]
            if character == "\\" {
                index += 1
                guard index < characters.count else {
                    return nil
                }
                value.append(characters[index])
                index += 1
                continue
            }
            if character == "\"" {
                index += 1
                return value
            }
            value.append(character)
            index += 1
        }
        return nil
    }

    private func skipWhitespace(_ index: inout Int) {
        while index < characters.count, characters[index].isWhitespace {
            index += 1
        }
    }

    private func consumeObjectStart(_ index: inout Int) -> Bool { consume("{", &index) }
    private func consumeObjectEnd(_ index: inout Int) -> Bool { consume("}", &index) }
    private func consumeArrayEnd(_ index: inout Int) -> Bool { consume("]", &index) }
    private func consumeColon(_ index: inout Int) -> Bool { consume(":", &index) }
    private func consumeComma(_ index: inout Int) -> Bool { consume(",", &index) }

    private func consume(_ character: Character, _ index: inout Int) -> Bool {
        guard index < characters.count, characters[index] == character else {
            return false
        }
        index += 1
        return true
    }
}

private func buildInitialLayerGroups(definitions: LayerGroupDefinitions) -> [String: LayerGroup] {
    definitions.byID.reduce(into: [:]) { partial, entry in
        partial[entry.key] = LayerGroup(
            id: entry.key,
            label: entry.value.label,
            layers: [],
            avoidOverlap: entry.value.avoidOverlap
        )
    }
}

private func parseInitialTileSources(root: [String: Any]) -> [String: TileSource] {
    guard let sourceJSONByID = root["sources"] as? [String: [String: Any]] else {
        return [:]
    }

    return sourceJSONByID.reduce(into: [:]) { partial, entry in
        let sourceID = entry.key
        let sourceJSON = entry.value
        let type = (sourceJSON["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        partial[sourceID] = TileSource(
            id: sourceID,
            label: sourceID.replacingOccurrences(of: "[_-]", with: " ", options: .regularExpression)
                .split(separator: " ")
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }
                .joined(separator: " "),
            type: type,
            isRaster: type == "raster",
            layers: [],
            legend: parseSourceLegend(sourceJSON: sourceJSON),
            provider: ((sourceJSON["metadata"] as? [String: Any])?["provider"] as? String)
        )
    }
}

private func parseSourceLegend(sourceJSON: [String: Any]) -> SourceLegend? {
    guard let legendValue = sourceJSON["legend"] else {
        return nil
    }

    let legendObject: [String: Any]?
    if let legendDictionary = legendValue as? [String: Any] {
        legendObject = legendDictionary
    } else if let legendString = legendValue as? String,
              let data = legendString.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        legendObject = parsed
    } else {
        legendObject = nil
    }

    guard let legendObject,
          let type = (legendObject["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
          let title = (legendObject["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !title.isEmpty,
          let itemsArray = legendObject["items"] as? [[String: Any]] else {
        return nil
    }

    let items = itemsArray.compactMap { item -> LegendItem? in
        guard let label = (item["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let color = (item["color"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty,
              !color.isEmpty else {
            return nil
        }
        return LegendItem(label: label, color: color)
    }

    switch type {
    case "color-scale", "colour-scale":
        guard !items.isEmpty else { return nil }
        return .colorScale(ColorScaleLegend(
            title: title,
            unit: (legendObject["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            items: items
        ))
    case "color-wheel":
        guard (2...8).contains(items.count), items.count == itemsArray.count else { return nil }
        return .colorWheel(ColorWheelLegend(
            title: title,
            unit: (legendObject["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            items: items
        ))
    default:
        return nil
    }
}

private func resolveRasterOpacity(_ paint: [String: Any]?) -> Double? {
    guard let paint else {
        return nil
    }

    if let opacity = paint["raster-opacity"] as? Double {
        return opacity
    }
    if let opacity = paint["raster-opacity"] as? Int {
        return Double(opacity)
    }
    if let opacity = paint["raster-opacity"] as? NSNumber {
        return opacity.doubleValue
    }
    if let rasterOpacity = paint["raster-opacity"] as? [String: Any],
       let stops = rasterOpacity["stops"] as? [[Any]],
       let last = stops.last,
       last.count == 2 {
        if let opacity = last[1] as? Double {
            return opacity
        }
        if let opacity = last[1] as? Int {
            return Double(opacity)
        }
        if let opacity = last[1] as? NSNumber {
            return opacity.doubleValue
        }
    }

    return nil
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
