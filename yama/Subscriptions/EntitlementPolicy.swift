import Foundation

enum EntitlementPolicy {
    static func canAccess(
        _ accessLevel: EntitlementAccessLevel,
        entitlements: UserEntitlements
    ) -> Bool {
        entitlements.allows(accessLevel)
    }

    static func canOpenRegion(
        _ region: NavRegion,
        entitlements: UserEntitlements
    ) -> Bool {
        region.available && canAccess(region.access, entitlements: entitlements)
    }

    static func isRegionLocked(
        _ region: NavRegion,
        entitlements: UserEntitlements
    ) -> Bool {
        region.available && !canAccess(region.access, entitlements: entitlements)
    }
}
