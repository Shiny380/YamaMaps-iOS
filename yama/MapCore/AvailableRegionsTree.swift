import Foundation

struct AvailableRegionsTree: Equatable, Sendable {
    let providers: [MapRegionProvider]

    init(providers: [MapRegionProvider]) {
        self.providers = providers
    }

    var root: NavRegion? {
        buildAvailableRegionsRoot(from: providers)
    }

    var availableLeafRegions: [NavRegion] {
        guard let root else {
            return []
        }

        return flatten(regions: root.subRegions)
            .filter { region in
                region.available &&
                    region.subRegions.isEmpty &&
                    !region.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
    }

    func providerRegion(for providerID: String) -> NavRegion? {
        root?.subRegions.first { $0.id == providerRegionID(providerID) }
    }

    private func flatten(regions: [NavRegion]) -> [NavRegion] {
        regions.flatMap { region in
            [region] + flatten(regions: region.subRegions)
        }
    }
}
