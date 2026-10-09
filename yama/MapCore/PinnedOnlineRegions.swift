import Foundation

/// Tile IDs are optional for parent regions. Keep the full path as their identity.
struct PinnedOnlineRegion: Codable, Hashable, Sendable {
    let providerID: String
    let pathNames: [String]
    let regionID: String
}

struct ResolvedPinnedOnlineRegion {
    let pin: PinnedOnlineRegion
    let region: NavRegion
    let path: [NavRegion]
}

private func findPinnedRegionPath(
    in regions: [NavRegion],
    matching: (NavRegion) -> Bool
) -> [NavRegion]? {
    for region in regions {
        if matching(region) { return [region] }
        if let childPath = findPinnedRegionPath(in: region.subRegions, matching: matching) {
            return [region] + childPath
        }
    }
    return nil
}

func makeOnlineRegionPin(
    for region: NavRegion,
    in providers: [MapRegionProvider],
    providerID: String? = nil
) -> PinnedOnlineRegion? {
    guard region.available else { return nil }
    for provider in providers where providerID == nil || provider.id == providerID {
        if let path = findPinnedRegionPath(in: provider.navRegions, matching: { $0 == region }) {
            return PinnedOnlineRegion(
                providerID: provider.id,
                pathNames: path.map(\.name),
                regionID: region.id
            )
        }
    }
    return nil
}

func resolveOnlineRegionPin(
    _ pin: PinnedOnlineRegion,
    in providers: [MapRegionProvider]
) -> ResolvedPinnedOnlineRegion? {
    guard let provider = providers.first(where: { $0.id == pin.providerID }) else { return nil }
    let path: [NavRegion]

    if !pin.regionID.isEmpty {
        guard let found = findPinnedRegionPath(in: provider.navRegions, matching: { $0.id == pin.regionID }) else {
            return nil
        }
        path = found
    } else {
        var current = provider.navRegions
        var resolved: [NavRegion] = []
        for name in pin.pathNames {
            guard let node = current.first(where: { $0.name == name }) else { return nil }
            resolved.append(node)
            current = node.subRegions
        }
        path = resolved
    }

    guard let region = path.last else { return nil }
    return ResolvedPinnedOnlineRegion(
        pin: PinnedOnlineRegion(providerID: pin.providerID, pathNames: path.map(\.name), regionID: pin.regionID),
        region: region,
        path: path
    )
}

func sameOnlineRegionPin(_ lhs: PinnedOnlineRegion, _ rhs: PinnedOnlineRegion) -> Bool {
    guard lhs.providerID == rhs.providerID else { return false }
    if !lhs.regionID.isEmpty || !rhs.regionID.isEmpty {
        return !lhs.regionID.isEmpty && lhs.regionID == rhs.regionID
    }
    return lhs.pathNames == rhs.pathNames
}

func toggleOnlineRegionPin(_ pin: PinnedOnlineRegion, in pins: [PinnedOnlineRegion]) -> [PinnedOnlineRegion] {
    if pins.contains(where: { sameOnlineRegionPin($0, pin) }) {
        return pins.filter { !sameOnlineRegionPin($0, pin) }
    }
    return pins + [pin]
}

/** Preserve saved order while removing duplicate pin identities. */
func distinctOnlineRegionPins(_ pins: [PinnedOnlineRegion]) -> [PinnedOnlineRegion] {
    var result: [PinnedOnlineRegion] = []
    for pin in pins where !result.contains(where: { sameOnlineRegionPin($0, pin) }) {
        result.append(pin)
    }
    return result
}

func reconcileOnlineRegionPins(
    _ pins: [PinnedOnlineRegion],
    with providers: [MapRegionProvider]
) -> [PinnedOnlineRegion] {
    distinctOnlineRegionPins(pins.compactMap { resolveOnlineRegionPin($0, in: providers)?.pin })
}

/** Removes pins by visible list position, preserving unresolved cached entries. */
func removeVisibleOnlineRegionPins(
    _ pins: [PinnedOnlineRegion],
    providers: [MapRegionProvider],
    atOffsets offsets: IndexSet
) -> [PinnedOnlineRegion] {
    let visible = pins.compactMap { resolveOnlineRegionPin($0, in: providers)?.pin }
    let removing = offsets.compactMap { visible.indices.contains($0) ? visible[$0] : nil }
    guard !removing.isEmpty else { return pins }
    return pins.filter { pin in
        !removing.contains { sameOnlineRegionPin($0, pin) }
    }
}

func moveOnlineRegionPins(
    _ pins: [PinnedOnlineRegion],
    fromOffsets source: IndexSet,
    toOffset destination: Int
) -> [PinnedOnlineRegion] {
    guard !source.isEmpty,
          source.allSatisfy({ pins.indices.contains($0) }),
          (0...pins.count).contains(destination) else { return pins }

    let moving = pins.enumerated().filter { source.contains($0.offset) }.map(\.element)
    var remaining = pins.enumerated().filter { !source.contains($0.offset) }.map(\.element)
    let insertionIndex = destination - source.filter { $0 < destination }.count
    remaining.insert(contentsOf: moving, at: insertionIndex)
    return remaining
}

/** Keep unresolved cached pins untouched while reordering those currently visible. */
func moveVisibleOnlineRegionPins(
    _ pins: [PinnedOnlineRegion],
    providers: [MapRegionProvider],
    fromOffsets source: IndexSet,
    toOffset destination: Int
) -> [PinnedOnlineRegion] {
    let visibleIndices = pins.indices.filter { resolveOnlineRegionPin(pins[$0], in: providers) != nil }
    let visible = visibleIndices.map { pins[$0] }
    let reordered = moveOnlineRegionPins(visible, fromOffsets: source, toOffset: destination)
    guard reordered != visible else { return pins }
    var updated = pins
    for (position, index) in visibleIndices.enumerated() {
        updated[index] = reordered[position]
    }
    return updated
}
