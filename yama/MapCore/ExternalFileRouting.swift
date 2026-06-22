import Foundation

enum ExternalFileOpenKind: String, Equatable, Sendable, Codable {
    case gpx
    case geoJSON
}

enum LibraryImportTab: String, Equatable, Sendable, Codable {
    case activities
    case plans
}

struct LibraryImportRoute: Equatable, Sendable, Codable {
    let kind: ExternalFileOpenKind
    let tab: LibraryImportTab
}

enum ExternalGeoJSONImportAction: Equatable, Sendable {
    case none
    case openTargetRegion
    case showError(String)
}

enum RegionOpenByIDResult: Equatable, Sendable {
    case online
    case offline
    case unresolved
}

func resolveExternalFileOpenKind(
    mimeType: String?,
    lastPathComponent: String?
) -> ExternalFileOpenKind? {
    let normalizedMimeType = mimeType?
        .split(separator: ";", maxSplits: 1)
        .first
        .map(String.init)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()

    switch normalizedMimeType {
    case "application/gpx+xml":
        return .gpx
    case "application/xml", "text/xml":
        if resolveExternalFileExtension(lastPathComponent) == "gpx" {
            return .gpx
        }
    case "application/geo+json":
        return .geoJSON
    case "application/json":
        if resolveExternalFileExtension(lastPathComponent) == "geojson" {
            return .geoJSON
        }
    default:
        break
    }

    switch resolveExternalFileExtension(lastPathComponent) {
    case "gpx":
        return .gpx
    case "geojson":
        return .geoJSON
    default:
        return nil
    }
}

func resolveExternalFileDisplayName(_ lastPathComponent: String?) -> String? {
    lastPathComponent?.split(separator: "/").last.map(String.init)
}

func resolveLibraryImportRoute(
    mimeType: String?,
    displayName: String?,
    lastPathComponent: String?
) -> LibraryImportRoute? {
    guard let kind = resolveExternalFileOpenKind(
        mimeType: mimeType,
        lastPathComponent: displayName ?? lastPathComponent
    ) else {
        return nil
    }

    return LibraryImportRoute(
        kind: kind,
        tab: kind == .gpx ? .activities : .plans
    )
}

func resolveExternalGeoJSONImportAction(
    targetRegionID: String,
    activeCanvasRegionID: String?,
    openResult: RegionOpenByIDResult?
) -> ExternalGeoJSONImportAction {
    if targetRegionID == activeCanvasRegionID {
        return .none
    }

    switch openResult {
    case .online, .offline:
        return .openTargetRegion
    case .unresolved:
        return .showError("Imported GeoJSON region not available in app.")
    case nil:
        return .none
    }
}

func geoJSONImportSuccessMessage(
    savedCanvasName: String,
    targetRegionID: String,
    activeCanvasRegionID: String?,
    skippedFeatureCount: Int
) -> String {
    let importSummary: String
    if targetRegionID == activeCanvasRegionID {
        importSummary = "Imported \(savedCanvasName)."
    } else {
        importSummary = "Imported \(savedCanvasName) into region \(targetRegionID)."
    }

    guard skippedFeatureCount > 0 else {
        return importSummary
    }

    let featureLabel = skippedFeatureCount == 1 ? "feature" : "features"
    return "\(importSummary) Skipped \(skippedFeatureCount) \(featureLabel)."
}

private func resolveExternalFileExtension(_ lastPathComponent: String?) -> String? {
    guard let displayName = resolveExternalFileDisplayName(lastPathComponent) else {
        return nil
    }
    let components = displayName.split(separator: ".", omittingEmptySubsequences: false)
    guard components.count > 1 else {
        return nil
    }
    return String(components.last ?? "")
        .lowercased()
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .nilIfEmpty
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
