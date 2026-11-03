import Foundation

struct MapRegionProvider: Equatable, Sendable {
    let id: String
    let name: String
    let navRegions: [NavRegion]
}

struct NavRegionConditionsReport: Equatable, Sendable {
    let name: String?
    let description: String?
    let url: String
}

struct NavRegionInfo: Equatable, Sendable {
    let description: String?
    let demPrecision: String?
    let conditionsReport: NavRegionConditionsReport?
}

struct RegionBounds: Equatable, Sendable, Codable {
    let north: Double
    let east: Double
    let south: Double
    let west: Double
}

extension RegionBounds {
    var isValid: Bool {
        (-90...90).contains(north) &&
            (-90...90).contains(south) &&
            (-180...180).contains(east) &&
            (-180...180).contains(west) &&
            north >= south
    }

    func contains(latitude: Double, longitude: Double) -> Bool {
        guard isValid, latitude <= north, latitude >= south else {
            return false
        }
        return west <= east
            ? longitude >= west && longitude <= east
            : longitude >= west || longitude <= east
    }
}

enum RegionNameDisplayMode: String, CaseIterable, Sendable {
    case nativeEnglish, englishOnly, nativeOnly, englishNative

    var title: String {
        switch self {
        case .nativeEnglish: "Native + English"
        case .englishNative: "English + Native"
        case .englishOnly: "English only"
        case .nativeOnly: "Native only"
        }
    }
}

struct RegionDisplayPreferences: Equatable, Sendable {
    let nameMode: RegionNameDisplayMode
    let showFlags: Bool

    init(nameMode: RegionNameDisplayMode = .nativeEnglish, showFlags: Bool = true) {
        self.nameMode = nameMode
        self.showFlags = showFlags
    }
}

struct NavRegion: Equatable, Sendable {
    private static let isoCountryCodes = Set(Locale.Region.isoRegions.map(\.identifier))

    let id: String
    let name: String
    let nameNonLatin: String?
    let countryCode: String?
    let bounds: RegionBounds?
    let available: Bool
    let subRegions: [NavRegion]
    let availableStyleIDs: [String]
    let defaultStyleID: String?
    let info: NavRegionInfo?
    let access: EntitlementAccessLevel

    init(
        id: String,
        name: String,
        bounds: RegionBounds?,
        available: Bool,
        subRegions: [NavRegion],
        availableStyleIDs: [String],
        defaultStyleID: String?,
        info: NavRegionInfo?,
        access: EntitlementAccessLevel = .free,
        nameNonLatin: String? = nil,
        countryCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.nameNonLatin = nameNonLatin
        self.countryCode = countryCode
        self.bounds = bounds
        self.available = available
        self.subRegions = subRegions
        self.availableStyleIDs = availableStyleIDs
        self.defaultStyleID = defaultStyleID
        self.info = info
        self.access = access
    }

    var displayName: String {
        guard let nonLatinName = nameNonLatin?.trimmingCharacters(in: .whitespacesAndNewlines),
              !nonLatinName.isEmpty else { return name }
        return "\(nonLatinName)  ·  \(name)"
    }

    var flagEmoji: String? {
        guard let code = countryCode?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              code.utf8.count == 2,
              Self.isoCountryCodes.contains(code) else { return nil }
        return code.utf8.map { String(UnicodeScalar(0x1F1E6 + Int($0) - 65)!) }.joined()
    }

    var displayLabel: String {
        formattedDisplayLabel(preferences: RegionDisplayPreferences())
    }

    func formattedDisplayLabel(preferences: RegionDisplayPreferences) -> String {
        let native = nameNonLatin?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nativeName = native?.isEmpty == false ? native : nil
        let names: String
        switch preferences.nameMode {
        case .nativeEnglish:
            names = nativeName.map { "\($0)  ·  \(name)" } ?? name
        case .englishNative:
            names = nativeName.map { "\(name)  ·  \($0)" } ?? name
        case .englishOnly:
            names = name
        case .nativeOnly:
            names = nativeName ?? name
        }
        return preferences.showFlags ? (flagEmoji.map { "\($0) \(names)" } ?? names) : names
    }
}

struct RefreshAvailableRegionsResult: Equatable, Sendable {
    let providers: [MapRegionProvider]
    let changed: Bool
}

enum AvailableRegionsRepositoryError: Error, Equatable {
    case invalidResponse(statusCode: Int)
    case parseFailed
}

struct AvailableRegionsRepository {
    private let store: any AvailableRegionsCacheStoring
    private let client: SharedAuthenticatedHTTPClient
    private let endpoints: ServerEndpointBuilder
    private let now: () -> Int64

    init(
        store: any AvailableRegionsCacheStoring = AvailableRegionsStore(),
        client: SharedAuthenticatedHTTPClient,
        endpoints: ServerEndpointBuilder = ServerEndpointBuilder(),
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.store = store
        self.client = client
        self.endpoints = endpoints
        self.now = now
    }

    func loadCachedRegions() throws -> [MapRegionProvider]? {
        guard let snapshot = try store.loadSnapshot() else {
            return nil
        }
        return Self.parseProviders(from: Data(snapshot.rawJSON.utf8))
    }

    func refreshRegions(forceRefresh: Bool = false) async throws -> RefreshAvailableRegionsResult {
        let headers = forceRefresh
            ? [
                "Cache-Control": "no-cache, no-store, max-age=0",
                "Pragma": "no-cache"
            ]
            : [:]
        let response = try await client.send(
            HTTPRequest(
                url: try endpoints.availableRegionsURL(),
                cachePolicy: forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy,
                headers: headers
            )
        )

        guard (200..<300).contains(response.statusCode) else {
            throw AvailableRegionsRepositoryError.invalidResponse(statusCode: response.statusCode)
        }

        guard let providers = Self.parseProviders(from: response.body), !providers.isEmpty else {
            throw AvailableRegionsRepositoryError.parseFailed
        }

        let rawJSON = String(decoding: response.body, as: UTF8.self)
        let nextHash = NetworkCacheSupport.hashPayload(rawJSON)
        let currentSnapshot = try store.loadSnapshot()
        let changed = currentSnapshot?.contentHash != nextHash
        if changed {
            try store.saveSnapshot(
                AvailableRegionsCacheSnapshot(
                    rawJSON: rawJSON,
                    contentHash: nextHash,
                    updatedAtEpochMs: now()
                )
            )
        }

        return RefreshAvailableRegionsResult(providers: providers, changed: changed)
    }

    static func parseProviders(from data: Data) -> [MapRegionProvider]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let providerIDs = orderedTopLevelKeys(in: data, fallbackKeys: Array(json.keys))
        var providers: [MapRegionProvider] = []
        for providerID in providerIDs {
            guard let providerJSON = json[providerID] as? [String: Any] else { continue }
            let providerName = (providerJSON["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            var navRegions: [NavRegion] = []
            for item in ((providerJSON["nav_regions"] as? [Any]) ?? []) {
                guard let regionJSON = item as? [String: Any] else { continue }
                if let region = parseNavRegion(regionJSON) {
                    navRegions.append(region)
                }
            }
            providers.append(MapRegionProvider(
                id: providerID,
                name: (providerName?.isEmpty == false ? providerName! : providerID),
                navRegions: navRegions
            ))
        }

        return providers.isEmpty ? nil : providers
    }

    private static func orderedTopLevelKeys(in data: Data, fallbackKeys: [String]) -> [String] {
        let raw = String(decoding: data, as: UTF8.self)
        var keys: [String] = []
        var depth = 0
        var index = raw.startIndex

        while index < raw.endIndex {
            let character = raw[index]
            if character == "\"" {
                let keyStart = raw.index(after: index)
                var cursor = keyStart
                var value = ""
                var isEscaped = false
                while cursor < raw.endIndex {
                    let next = raw[cursor]
                    if isEscaped {
                        value.append(next)
                        isEscaped = false
                    } else if next == "\\" {
                        isEscaped = true
                    } else if next == "\"" {
                        break
                    } else {
                        value.append(next)
                    }
                    cursor = raw.index(after: cursor)
                }

                if cursor < raw.endIndex, depth == 1 {
                    var lookahead = raw.index(after: cursor)
                    while lookahead < raw.endIndex, raw[lookahead].isWhitespace {
                        lookahead = raw.index(after: lookahead)
                    }
                    if lookahead < raw.endIndex, raw[lookahead] == ":" {
                        keys.append(value)
                    }
                }
                index = cursor < raw.endIndex ? raw.index(after: cursor) : cursor
                continue
            }

            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth = max(0, depth - 1)
            }
            index = raw.index(after: index)
        }

        let uniqueOrderedKeys = keys.reduce(into: [String]()) { result, key in
            if fallbackKeys.contains(key), !result.contains(key) {
                result.append(key)
            }
        }
        let missingKeys = fallbackKeys.filter { !uniqueOrderedKeys.contains($0) }.sorted()
        return uniqueOrderedKeys + missingKeys
    }

    private static func parseNavRegion(_ json: [String: Any]) -> NavRegion? {
        let id = ((json["tile_id"] as? String) ?? "")
        let name = ((json["name"] as? String) ?? "")
        guard !name.isEmpty else { return nil }
        let nonLatinName = (json["name:nonlatin"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let countryCode = (json["country_code"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        let available = (json["available"] as? Bool) ?? true
        var subRegions: [NavRegion] = []
        for item in ((json["subRegions"] as? [Any]) ?? []) {
            guard let regionJSON = item as? [String: Any] else { continue }
            if let region = parseNavRegion(regionJSON) {
                subRegions.append(region)
            }
        }
        let bounds = parseBounds(json["bounds"] as? [String: Any])
        if bounds == nil && subRegions.isEmpty && available {
            return nil
        }

        var availableStyleIDs: [String] = []
        for item in ((json["available_styles"] as? [Any]) ?? []) {
            guard let styleID = item as? String else { continue }
            let trimmed = styleID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                availableStyleIDs.append(trimmed)
            }
        }
        let defaultStyleID = ((json["default_style"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let info = parseInfo(json["info"] as? [String: Any])

        return NavRegion(
            id: id,
            name: name,
            bounds: bounds,
            available: available,
            subRegions: subRegions,
            availableStyleIDs: availableStyleIDs,
            defaultStyleID: defaultStyleID.isEmpty ? nil : defaultStyleID,
            info: info,
            access: EntitlementAccessLevel(rawServerValue: json["access"] as? String),
            nameNonLatin: nonLatinName?.isEmpty == false ? nonLatinName : nil,
            countryCode: countryCode?.isEmpty == false ? countryCode : nil
        )
    }

    private static func parseBounds(_ json: [String: Any]?) -> RegionBounds? {
        guard let json else { return nil }
        return RegionBounds(
            north: json["north"] as? Double ?? 0,
            east: json["east"] as? Double ?? 0,
            south: json["south"] as? Double ?? 0,
            west: json["west"] as? Double ?? 0
        )
    }

    private static func parseInfo(_ json: [String: Any]?) -> NavRegionInfo? {
        guard let json else { return nil }
        let description = ((json["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let demPrecision = ((json["dem_precision"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let conditionsReport = parseConditionsReport(json["conditions_report"] as? [String: Any])
        if description.isEmpty && demPrecision.isEmpty && conditionsReport == nil {
            return nil
        }
        return NavRegionInfo(
            description: description.isEmpty ? nil : description,
            demPrecision: demPrecision.isEmpty ? nil : demPrecision,
            conditionsReport: conditionsReport
        )
    }

    private static func parseConditionsReport(_ json: [String: Any]?) -> NavRegionConditionsReport? {
        guard let json,
              let rawURL = json["url"] as? String,
              let url = validatedExternalHTTPURL(rawURL) else {
            return nil
        }
        let name = ((json["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let description = ((json["description"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return NavRegionConditionsReport(
            name: name.isEmpty ? nil : name,
            description: description.isEmpty ? nil : description,
            url: url
        )
    }

    private static func validatedExternalHTTPURL(_ rawURL: String) -> String? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return trimmed
    }
}
