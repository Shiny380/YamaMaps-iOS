import Foundation

enum ExportScope: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
    case selectedDrawing
    case entireCanvas

    var label: String {
        switch self {
        case .selectedDrawing:
            "Selected drawing"
        case .entireCanvas:
            "Entire canvas"
        }
    }

    var metadataValue: String {
        switch self {
        case .selectedDrawing:
            "selected_drawing"
        case .entireCanvas:
            "entire_canvas"
        }
    }
}

enum DrawingExportFormat: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
    case geoJSON
    case gpx

    var label: String {
        switch self {
        case .geoJSON:
            "GeoJSON"
        case .gpx:
            "GPX"
        }
    }

    var mimeType: String {
        switch self {
        case .geoJSON:
            "application/geo+json"
        case .gpx:
            "application/gpx+xml"
        }
    }

    var fileExtension: String {
        switch self {
        case .geoJSON:
            ".geojson"
        case .gpx:
            ".gpx"
        }
    }
}

struct ExportableCanvasMetadata: Equatable, Sendable, Codable {
    let regionID: String?
    let canvasName: String?
    let canvasNotes: String?
    let canvasID: String?
    let exportedAt: String

    init(
        regionID: String? = nil,
        canvasName: String? = nil,
        canvasNotes: String? = nil,
        canvasID: String? = nil,
        exportedAt: String
    ) {
        self.regionID = regionID
        self.canvasName = canvasName
        self.canvasNotes = canvasNotes
        self.canvasID = canvasID
        self.exportedAt = exportedAt
    }
}

func canExportCommittedDrawings(
    hasCommittedDrawings: Bool,
    hasActiveStroke: Bool
) -> Bool {
    hasCommittedDrawings && !hasActiveStroke
}

func drawingSessionExportScopes() -> [ExportScope] {
    ExportScope.allCases
}

func drawingExportFormats(
    drawings: [MapDrawing],
    scope: ExportScope,
    selectedDrawingID: String?
) -> [DrawingExportFormat] {
    var formats: [DrawingExportFormat] = [.geoJSON]
    if DrawingGPXExporter.canExportSelectedDrawingAsGPX(
        drawings: drawings,
        scope: scope,
        selectedDrawingID: selectedDrawingID
    ) {
        formats.append(.gpx)
    }
    return formats
}

func savedCanvasExportScopes() -> [ExportScope] {
    [.entireCanvas]
}

func savedCanvasExportFormats() -> [DrawingExportFormat] {
    [.geoJSON]
}

func resolveInitialExportScope(
    availableScopes: [ExportScope],
    preferredScope: ExportScope,
    hasSelectedDrawing: Bool
) -> ExportScope {
    precondition(!availableScopes.isEmpty, "availableScopes must not be empty.")

    if availableScopes.contains(preferredScope),
       preferredScope != .selectedDrawing || hasSelectedDrawing {
        return preferredScope
    }

    if hasSelectedDrawing, availableScopes.contains(.selectedDrawing) {
        return .selectedDrawing
    }

    return availableScopes[0]
}

func buildDrawingExportFileName(
    regionID: String?,
    canvasName: String?,
    selectedDrawingID: String?,
    scope: ExportScope,
    format: DrawingExportFormat,
    exportDate: Date = Date(),
    calendar: Calendar = Calendar(identifier: .gregorian)
) -> String {
    var components = [
        sanitizeDrawingExportFileNamePart(regionID, fallback: "region"),
        sanitizeDrawingExportFileNamePart(canvasName, fallback: "canvas")
    ]

    if scope == .selectedDrawing, let selectedDrawingID {
        components.append("drawing-\(selectedDrawingID)")
    }

    components.append(exportDateString(exportDate, calendar: calendar))
    return components.joined(separator: "_") + format.fileExtension
}

func normalizeDrawingExportFileName(_ fileName: String, format: DrawingExportFormat) -> String {
    let stem = stripDrawingExportFileExtension(fileName)
    let trimmedStem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedStem = trimmedStem.isEmpty ? "export" : trimmedStem
    return normalizedStem + format.fileExtension
}

func normalizeGeoJSONFileName(_ fileName: String) -> String {
    normalizeDrawingExportFileName(fileName, format: .geoJSON)
}

func stripGeoJSONFileExtension(_ fileName: String) -> String {
    stripDrawingExportFileExtension(fileName)
}

func stripDrawingExportFileExtension(_ fileName: String) -> String {
    DrawingExportFormat.allCases.reduce(fileName.trimmingCharacters(in: .whitespacesAndNewlines)) { partialResult, format in
        stripOptionalFileExtension(partialResult, suffix: format.fileExtension)
    }
}

private func exportDateString(_ date: Date, calendar: Calendar) -> String {
    var calendar = calendar
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    let components = calendar.dateComponents([.year, .month, .day], from: date)
    let year = components.year ?? 0
    let month = components.month ?? 0
    let day = components.day ?? 0
    return String(format: "%04d-%02d-%02d", year, month, day)
}

private func sanitizeDrawingExportFileNamePart(_ value: String?, fallback: String) -> String {
    let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return fallback
    }

    let sanitized = trimmed
        .replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
        .trimmingCharacters(in: CharacterSet(charactersIn: "-_ ."))
        .replacingOccurrences(of: " ", with: "-")

    return sanitized.isEmpty ? fallback : sanitized
}

private func stripOptionalFileExtension(_ value: String, suffix: String) -> String {
    value.lowercased().hasSuffix(suffix.lowercased())
        ? String(value.dropLast(suffix.count))
        : value
}
