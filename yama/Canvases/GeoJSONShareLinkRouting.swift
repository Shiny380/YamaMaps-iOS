import Foundation

struct PendingGeoJSONShareLink: Equatable, Sendable, Codable {
    let documentID: String
    let token: String
}

enum GeoJSONShareLinkRouting {
    static let scheme = "https"
    static let host = "yamamaps.com"

    static func buildURL(documentID: String, token: String) throws -> URL {
        guard UUID(uuidString: documentID)?.uuidString.caseInsensitiveCompare(documentID) == .orderedSame else {
            throw GeoJSONShareLinkRoutingError.invalidDocumentID
        }
        let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedToken.isEmpty else {
            throw GeoJSONShareLinkRoutingError.missingToken
        }

        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = "/share/plan/\(documentID)"
        components.queryItems = [URLQueryItem(name: "token", value: normalizedToken)]
        guard let url = components.url else {
            throw GeoJSONShareLinkRoutingError.invalidURL
        }
        return url
    }

    static func parse(_ url: URL) -> PendingGeoJSONShareLink? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme,
              components.host?.lowercased() == host,
              components.port == nil || components.port == 443,
              components.user == nil,
              components.password == nil,
              components.fragment == nil else {
            return nil
        }

        let path = components.percentEncodedPath
        guard !path.hasSuffix("/") else {
            return nil
        }
        let segments = path.split(separator: "/", omittingEmptySubsequences: true)
        guard segments.count == 3,
              segments[0] == "share",
              segments[1] == "plan",
              let decodedDocumentID = String(segments[2]).removingPercentEncoding,
              UUID(uuidString: decodedDocumentID)?.uuidString.caseInsensitiveCompare(decodedDocumentID) == .orderedSame else {
            return nil
        }

        let tokenItems = (components.queryItems ?? []).filter { $0.name == "token" }
        guard tokenItems.count == 1,
              let tokenValue = tokenItems[0].value else {
            return nil
        }
        let token = tokenValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            return nil
        }

        return PendingGeoJSONShareLink(documentID: decodedDocumentID, token: token)
    }

    static func isShareRoute(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.scheme?.lowercased() == scheme &&
            components.host?.lowercased() == host &&
            (components.port == nil || components.port == 443) &&
            components.user == nil &&
            components.password == nil &&
            components.percentEncodedPath.hasPrefix("/share/plan/")
    }
}

enum GeoJSONShareLinkRoutingError: Error, Equatable {
    case invalidDocumentID
    case missingToken
    case invalidURL
}

struct PendingGeoJSONShareLinkStore {
    private let defaults: UserDefaults
    private let key: String

    init(
        defaults: UserDefaults = .standard,
        key: String = "pendingGeoJSONShareLink"
    ) {
        self.defaults = defaults
        self.key = key
    }

    func load() -> PendingGeoJSONShareLink? {
        guard let data = defaults.data(forKey: key) else {
            return nil
        }
        return try? JSONDecoder().decode(PendingGeoJSONShareLink.self, from: data)
    }

    func save(_ link: PendingGeoJSONShareLink) {
        guard let data = try? JSONEncoder().encode(link) else {
            return
        }
        defaults.set(data, forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}
