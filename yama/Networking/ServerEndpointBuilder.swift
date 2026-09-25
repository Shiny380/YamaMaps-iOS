import Foundation

struct ServerEndpointBuilder {
    private let environmentProvider: any ServerEnvironmentProviding

    init(environmentProvider: any ServerEnvironmentProviding = RuntimeServerEnvironment.shared) {
        self.environmentProvider = environmentProvider
    }

    func onlineURL() throws -> URL {
        try environmentProvider.currentServerEnvironment().onlineURL()
    }

    func availableRegionsURL() throws -> URL {
        try url(pathSegments: ["available_regions"])
    }

    func baseStylesURL(id _: String) throws -> URL {
        try url(pathSegments: ["tiles", "styles.json"])
    }

    func styleURL(id: String) throws -> URL {
        try url(pathSegments: ["be", "styles", id, "style.json"])
    }

    func filteredStyleURL(styleID: String, selectedSourceIDs: [String]) throws -> URL {
        try url(
            pathSegments: ["be", "filteredstyle", styleID],
            queryItems: selectedSourceIDs.map { QueryItem(name: "source", value: $0) }
        )
    }

    func entitlementsURL() throws -> URL {
        try url(pathSegments: ["be", "me", "entitlements"])
    }

    func accountDeletionURL() throws -> URL {
        try url(pathSegments: ["be", "me"])
    }

    func appleSubscriptionSyncURL() throws -> URL {
        try url(pathSegments: ["be", "billing", "apple", "sync"])
    }

    func activityListURL() throws -> URL {
        try url(pathSegments: ["be", "activities", "list"])
    }

    func activityURL(activityID: String) throws -> URL {
        try url(pathSegments: ["be", "activities", activityID])
    }

    func activityGPXURL(activityID: String) throws -> URL {
        try url(pathSegments: ["be", "activities", activityID, "gpx"])
    }

    func geoJSONPrivateListURL() throws -> URL {
        try url(pathSegments: ["be", "geojson", "list"])
    }

    func geoJSONPrivateCreateURL() throws -> URL {
        try url(pathSegments: ["be", "geojson"])
    }

    func geoJSONPrivateDocumentURL(documentID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID])
    }

    func geoJSONPrivateDocumentDownloadURL(documentID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "geojson"])
    }

    func geoJSONPublishURL(documentID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "publish"])
    }

    func geoJSONDocumentMembersURL(documentID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "members"])
    }

    func geoJSONDocumentMemberURL(documentID: String, userID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "members", userID])
    }

    func geoJSONDocumentShareLinksURL(documentID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "share-links"])
    }

    func geoJSONDocumentShareLinkURL(documentID: String, linkID: String) throws -> URL {
        try url(pathSegments: ["be", "geojson", documentID, "share-links", linkID])
    }

    func userSearchURL(query: String) throws -> URL {
        try url(
            pathSegments: ["be", "users", "search"],
            queryItems: [QueryItem(name: "q", value: query)]
        )
    }

    func publishedGeoJSONListURL(
        title: String? = nil,
        bbox: String? = nil,
        limit: Int? = nil,
        offset: Int? = nil
    ) throws -> URL {
        try url(
            pathSegments: ["be", "published", "geojson"],
            queryItems: [
                QueryItem(name: "title", value: title),
                QueryItem(name: "bbox", value: bbox),
                QueryItem(name: "limit", value: limit.map(String.init)),
                QueryItem(name: "offset", value: offset.map(String.init))
            ]
        )
    }

    func publishedGeoJSONDetailURL(slug: String) throws -> URL {
        try url(pathSegments: ["be", "published", "geojson", slug])
    }

    func publishedGeoJSONDownloadURL(slug: String) throws -> URL {
        try url(pathSegments: ["be", "published", "geojson", slug, "geojson"])
    }

    func publishedGeoJSONReportURL(slug: String) throws -> URL {
        try url(pathSegments: ["be", "published", "geojson", slug, "report"])
    }

    func styleID(from styleURL: URL?) -> String? {
        guard let styleURL, !styleURL.absoluteString.isEmpty else { return nil }
        let absoluteString = styleURL.absoluteString
        let marker = "/styles/"
        guard let markerRange = absoluteString.range(of: marker) else { return nil }

        let startIndex = markerRange.upperBound
        guard let endRange = absoluteString.range(of: "/style.json", range: startIndex..<absoluteString.endIndex),
              startIndex < endRange.lowerBound else {
            return nil
        }

        let styleID = String(absoluteString[startIndex..<endRange.lowerBound])
        return styleID.isEmpty ? nil : styleID
    }

    private func url(pathSegments: [String], queryItems: [QueryItem] = []) throws -> URL {
        let baseURL = try pathSegments.reduce(onlineURL()) { partialURL, pathSegment in
            partialURL.appending(path: pathSegment)
        }

        let encodedQuery = queryItems
            .compactMap { item -> String? in
                guard let value = item.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !value.isEmpty else {
                    return nil
                }
                return Self.encodeQueryValue(item.name) + "=" + Self.encodeQueryValue(value)
            }
            .joined(separator: "&")

        guard !encodedQuery.isEmpty else {
            return baseURL
        }

        guard let url = URL(string: baseURL.absoluteString + "?" + encodedQuery) else {
            throw ServerEnvironmentError.invalidServerURL
        }
        return url
    }

    private struct QueryItem {
        let name: String
        let value: String?
    }

    private static func encodeQueryValue(_ value: String) -> String {
        let encoded = value.addingPercentEncoding(withAllowedCharacters: urlQueryValueAllowed) ?? value
        return encoded.replacingOccurrences(of: "%20", with: "+")
    }

    private static let urlQueryValueAllowed: CharacterSet = {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":#[]@!$&'()*+,;=/?)")
        return allowed
    }()
}
