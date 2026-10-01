import SwiftUI

enum PlanOwnershipFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case mine
    case shared

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .mine: "Mine"
        case .shared: "Shared"
        }
    }

    func includes(isShared: Bool) -> Bool {
        switch self {
        case .all: true
        case .mine: !isShared
        case .shared: isShared
        }
    }
}

func planRowIsShared(_ row: LibraryPlanRow, currentUserID: String) -> Bool {
    switch row {
    case let .local(local):
        local.canvas.isSharedPlan
    case let .cloud(cloud):
        cloud.summary.isShared(with: currentUserID)
    }
}

func filterPlanLibraryGroups(
    _ groups: [LibraryRegionGroup<LibraryPlanRow>],
    filter: PlanOwnershipFilter,
    currentUserID: String
) -> [LibraryRegionGroup<LibraryPlanRow>] {
    groups.compactMap { group in
        let items = group.items.filter {
            filter.includes(isShared: planRowIsShared($0, currentUserID: currentUserID))
        }
        guard !items.isEmpty else { return nil }
        return LibraryRegionGroup(
            regionID: group.regionID,
            regionDisplayLabel: group.regionDisplayLabel,
            items: items
        )
    }
}

struct PlanOwnershipFilterView: View {
    @Binding var selection: PlanOwnershipFilter

    var body: some View {
        Picker("Plan ownership", selection: $selection) {
            ForEach(PlanOwnershipFilter.allCases) { filter in
                Text(filter.label).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Plan ownership")
    }
}

struct SharedPlanIndicatorView: View {
    let permission: GeoJSONDocumentPermission
    var isLinkAccess = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: isLinkAccess ? "link" : "person.2.fill")
            Text(permission.label)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: true, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(permission.label), \(isLinkAccess ? "shared via link" : "shared directly")"
        )
    }
}
