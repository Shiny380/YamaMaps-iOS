import Foundation

enum GeoJSONPublishedVisibility: String, Codable, Sendable {
    case `public` = "public"
    case unlisted = "unlisted"
}

enum GeoJSONPublishedReportReason: String, Codable, Sendable {
    case spam = "spam"
    case offensive = "offensive"
    case dangerous = "dangerous"
    case privacy = "privacy"
    case copyright = "copyright"
    case other = "other"
}

struct GeoJSONBoundingBox: Equatable, Sendable, Codable {
    let minLongitude: Double
    let minLatitude: Double
    let maxLongitude: Double
    let maxLatitude: Double

    init(minLongitude: Double, minLatitude: Double, maxLongitude: Double, maxLatitude: Double) {
        self.minLongitude = minLongitude
        self.minLatitude = minLatitude
        self.maxLongitude = maxLongitude
        self.maxLatitude = maxLatitude
    }

    func toQueryValue() -> String {
        [minLongitude, minLatitude, maxLongitude, maxLatitude]
            .map { Self.numberString($0) }
            .joined(separator: ",")
    }

    func toList() -> [Double] {
        [minLongitude, minLatitude, maxLongitude, maxLatitude]
    }

    init?(jsonValue: Any?) {
        guard let values = jsonValue as? [Any], values.count == 4 else {
            return nil
        }
        guard let minLongitude = GeoJSONModelParser.double(values[0]),
              let minLatitude = GeoJSONModelParser.double(values[1]),
              let maxLongitude = GeoJSONModelParser.double(values[2]),
              let maxLatitude = GeoJSONModelParser.double(values[3]) else {
            return nil
        }
        self.init(
            minLongitude: minLongitude,
            minLatitude: minLatitude,
            maxLongitude: maxLongitude,
            maxLatitude: maxLatitude
        )
    }

    private static func numberString(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0 ... 16)).locale(Locale(identifier: "en_US_POSIX")))
    }
}

struct GeoJSONCoordinate: Equatable, Sendable, Codable {
    let longitude: Double
    let latitude: Double

    init(longitude: Double, latitude: Double) {
        self.longitude = longitude
        self.latitude = latitude
    }

    func toList() -> [Double] {
        [longitude, latitude]
    }

    init?(jsonValue: Any?) {
        guard let values = jsonValue as? [Any], values.count == 2 else {
            return nil
        }
        guard let longitude = GeoJSONModelParser.double(values[0]),
              let latitude = GeoJSONModelParser.double(values[1]) else {
            return nil
        }
        self.init(longitude: longitude, latitude: latitude)
    }
}

struct GeoJSONPrivateDocumentListItem: Codable, Equatable, Sendable {
    let documentID: String
    let ownerUserID: String
    let owner: GeoJSONDocumentMemberUser?
    let name: String
    let version: Int
    let permission: GeoJSONDocumentPermission
    let restrictions: Set<String>
    let sizeBytes: Int64
    let createdAt: String?
    let updatedAt: String?
    let publishedSlug: String?
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?

    private enum CodingKeys: String, CodingKey {
        case documentID, ownerUserID, owner, name, version, permission, restrictions, sizeBytes
        case createdAt, updatedAt, publishedSlug, bbox, centroid
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        documentID = try container.decode(String.self, forKey: .documentID)
        ownerUserID = try container.decodeIfPresent(String.self, forKey: .ownerUserID) ?? ""
        owner = try container.decodeIfPresent(GeoJSONDocumentMemberUser.self, forKey: .owner)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decode(Int.self, forKey: .version)
        permission = try container.decodeIfPresent(GeoJSONDocumentPermission.self, forKey: .permission) ?? .manager
        restrictions = try container.decodeIfPresent(Set<String>.self, forKey: .restrictions) ?? []
        sizeBytes = try container.decode(Int64.self, forKey: .sizeBytes)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        publishedSlug = try container.decodeIfPresent(String.self, forKey: .publishedSlug)
        bbox = try container.decodeIfPresent(GeoJSONBoundingBox.self, forKey: .bbox)
        centroid = try container.decodeIfPresent(GeoJSONCoordinate.self, forKey: .centroid)
    }

    init(
        documentID: String,
        ownerUserID: String = "",
        owner: GeoJSONDocumentMemberUser? = nil,
        name: String,
        version: Int,
        permission: GeoJSONDocumentPermission = .manager,
        restrictions: Set<String> = [],
        sizeBytes: Int64,
        createdAt: String? = nil,
        updatedAt: String? = nil,
        publishedSlug: String? = nil,
        bbox: GeoJSONBoundingBox? = nil,
        centroid: GeoJSONCoordinate? = nil
    ) {
        self.documentID = documentID
        self.ownerUserID = ownerUserID
        self.owner = owner
        self.name = name
        self.version = version
        self.permission = permission
        self.restrictions = restrictions
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.publishedSlug = publishedSlug
        self.bbox = bbox
        self.centroid = centroid
    }
}

struct GeoJSONPrivateDocumentListResponse: Equatable, Sendable {
    let documents: [GeoJSONPrivateDocumentListItem]
}

struct GeoJSONPrivateDocumentUpsertResponse: Equatable, Sendable {
    let documentID: String
    let version: Int
    let created: Bool
}

struct GeoJSONPrivateDocumentDetail: Equatable, Sendable {
    let documentID: String
    let owner: GeoJSONDocumentMemberUser
    let name: String
    let version: Int
    let permission: GeoJSONDocumentPermission
    let restrictions: Set<String>
    let sizeBytes: Int64
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?
    let createdAt: String
    let updatedAt: String
    let publishedSlug: String?
    let geoJSON: String

    init(
        documentID: String,
        owner: GeoJSONDocumentMemberUser,
        name: String,
        version: Int,
        permission: GeoJSONDocumentPermission,
        restrictions: Set<String> = [],
        sizeBytes: Int64,
        bbox: GeoJSONBoundingBox?,
        centroid: GeoJSONCoordinate?,
        createdAt: String,
        updatedAt: String,
        publishedSlug: String?,
        geoJSON: String
    ) {
        self.documentID = documentID
        self.owner = owner
        self.name = name
        self.version = version
        self.permission = permission
        self.restrictions = restrictions
        self.sizeBytes = sizeBytes
        self.bbox = bbox
        self.centroid = centroid
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.publishedSlug = publishedSlug
        self.geoJSON = geoJSON
    }

    var ownerUserID: String { owner.userID }
}

struct GeoJSONPublishMetadata: Equatable, Sendable {
    let id: String
    let sourceDocumentID: String
    let sourceVersion: Int
    let userID: String
    let title: String
    let description: String
    let slug: String
    let sizeBytes: Int64
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?
    let visibility: GeoJSONPublishedVisibility
    let moderationStatus: String
    let reportCount: Int
    let createdAt: String
    let updatedAt: String
}

struct GeoJSONPublishUpsertRequest: Equatable, Sendable {
    let title: String
    let description: String
    let visibility: GeoJSONPublishedVisibility

    func encodedData() throws -> Data {
        try GeoJSONModelParser.data([
            "title": title,
            "description": description,
            "visibility": visibility.rawValue
        ])
    }
}

struct GeoJSONPublishMetadataPatchRequest: Equatable, Sendable {
    let title: String?
    let description: String?
    let visibility: GeoJSONPublishedVisibility?

    init(title: String? = nil, description: String? = nil, visibility: GeoJSONPublishedVisibility? = nil) throws {
        guard title != nil || description != nil || visibility != nil else {
            throw GeoJSONModelValidationError.invalidPublishMetadataPatchRequest
        }
        self.title = title
        self.description = description
        self.visibility = visibility
    }

    func encodedData() throws -> Data {
        var json: [String: Any] = [:]
        if let title {
            json["title"] = title
        }
        if let description {
            json["description"] = description
        }
        if let visibility {
            json["visibility"] = visibility.rawValue
        }
        return try GeoJSONModelParser.data(json)
    }
}

struct GeoJSONPublishUpsertResponse: Equatable, Sendable {
    let publishedDocumentID: String
    let sourceDocumentID: String
    let sourceVersion: Int
    let slug: String
    let visibility: GeoJSONPublishedVisibility
    let created: Bool
}

struct GeoJSONPublishedListQuery: Equatable, Sendable {
    let title: String?
    let bbox: GeoJSONBoundingBox?
    let limit: Int
    let offset: Int

    init() {
        self.title = nil
        self.bbox = nil
        self.limit = 20
        self.offset = 0
    }

    init(title: String? = nil, bbox: GeoJSONBoundingBox? = nil, limit: Int = 20, offset: Int = 0) throws {
        guard (1 ... 100).contains(limit) else {
            throw GeoJSONModelValidationError.invalidPublishedListLimit(limit)
        }
        guard offset >= 0 else {
            throw GeoJSONModelValidationError.invalidPublishedListOffset(offset)
        }
        self.title = title
        self.bbox = bbox
        self.limit = limit
        self.offset = offset
    }
}

struct GeoJSONPublishedAuthor: Equatable, Sendable, Codable {
    let userID: String
    let username: String?
    let displayName: String?
    let avatarPath: String?
}

struct GeoJSONPublishedDocumentListItem: Equatable, Sendable {
    let slug: String
    let title: String
    let description: String
    let sizeBytes: Int64
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?
    let createdAt: String
    let updatedAt: String
    var author: GeoJSONPublishedAuthor? = nil
}

struct GeoJSONPublishedDocumentListResponse: Equatable, Sendable {
    let documents: [GeoJSONPublishedDocumentListItem]
    let limit: Int
    let offset: Int
}

struct GeoJSONPublishedDocumentDetail: Equatable, Sendable {
    let slug: String
    let title: String
    let description: String
    let sizeBytes: Int64
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?
    let visibility: GeoJSONPublishedVisibility?
    let moderationStatus: String?
    let reportCount: Int?
    let createdAt: String?
    let updatedAt: String?
    let geoJSON: String
    var author: GeoJSONPublishedAuthor? = nil
}

struct GeoJSONPublishedReportRequest: Equatable, Sendable {
    let reason: GeoJSONPublishedReportReason
    let details: String?

    func encodedData() throws -> Data {
        var json: [String: Any] = ["reason": reason.rawValue]
        if let details,
           !details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            json["details"] = details
        }
        return try GeoJSONModelParser.data(json)
    }
}

struct GeoJSONPublishedReportResponse: Equatable, Sendable {
    let reported: Bool
    let updatedExisting: Bool
    let moderationStatus: String
    let reportCount: Int
}

enum GeoJSONModelParser {
    static func parsePrivateDocumentListResponse(_ data: Data) throws -> GeoJSONPrivateDocumentListResponse {
        try parseObject(data, label: "private document list") { object in
            let documents = try requiredArray("documents", in: object).map { item in
                let object = try dictionary(item, label: "private document list item")
                return GeoJSONPrivateDocumentListItem(
                    documentID: try requiredString("documentId", in: object),
                    ownerUserID: try requiredString("ownerUserId", in: object),
                    name: try requiredString("name", in: object),
                    version: try requiredInt("version", in: object),
                    permission: try requiredEnum("permission", in: object),
                    restrictions: optionalStringSet("restrictions", in: object),
                    sizeBytes: try requiredInt64("sizeBytes", in: object),
                    createdAt: try requiredString("createdAt", in: object),
                    updatedAt: try requiredString("updatedAt", in: object),
                    publishedSlug: optionalString("publishedSlug", in: object),
                    bbox: GeoJSONBoundingBox(jsonValue: object["bbox"]),
                    centroid: GeoJSONCoordinate(jsonValue: object["centroid"])
                )
            }
            return GeoJSONPrivateDocumentListResponse(documents: documents)
        }
    }

    static func parsePrivateDocumentUpsertResponse(_ data: Data) throws -> GeoJSONPrivateDocumentUpsertResponse {
        try parseObject(data, label: "private document upsert") { object in
            GeoJSONPrivateDocumentUpsertResponse(
                documentID: try requiredString("documentId", in: object),
                version: try requiredInt("version", in: object),
                created: try requiredBool("created", in: object)
            )
        }
    }

    static func parsePrivateDocumentDetail(_ data: Data) throws -> GeoJSONPrivateDocumentDetail {
        try parseObject(data, label: "private document detail") { object in
            guard let ownerObject = object["owner"] as? [String: Any] else {
                throw GeoJSONParsingError.missingField("owner")
            }
            return GeoJSONPrivateDocumentDetail(
                documentID: try requiredString("documentId", in: object),
                owner: try GeoJSONSharingModelParser.documentUser(ownerObject),
                name: try requiredString("name", in: object),
                version: try requiredInt("version", in: object),
                permission: try requiredEnum("permission", in: object),
                restrictions: optionalStringSet("restrictions", in: object),
                sizeBytes: try requiredInt64("sizeBytes", in: object),
                bbox: GeoJSONBoundingBox(jsonValue: object["bbox"]),
                centroid: GeoJSONCoordinate(jsonValue: object["centroid"]),
                createdAt: try requiredString("createdAt", in: object),
                updatedAt: try requiredString("updatedAt", in: object),
                publishedSlug: optionalString("publishedSlug", in: object),
                geoJSON: try requiredGeoJSONString(in: object, keys: ["geoJson", "geojson"])
            )
        }
    }

    static func parsePublishMetadata(_ data: Data) throws -> GeoJSONPublishMetadata {
        try parseObject(data, label: "publish metadata") { object in
            GeoJSONPublishMetadata(
                id: try requiredString("id", in: object),
                sourceDocumentID: try requiredString("sourceDocumentId", in: object),
                sourceVersion: try requiredInt("sourceVersion", in: object),
                userID: try requiredString("userId", in: object),
                title: try requiredString("title", in: object),
                description: optionalStringOrBlank("description", in: object),
                slug: try requiredString("slug", in: object),
                sizeBytes: try requiredInt64("sizeBytes", in: object),
                bbox: GeoJSONBoundingBox(jsonValue: object["bbox"]),
                centroid: GeoJSONCoordinate(jsonValue: object["centroid"]),
                visibility: try requiredEnum("visibility", in: object),
                moderationStatus: try requiredString("moderationStatus", in: object),
                reportCount: try requiredInt("reportCount", in: object),
                createdAt: try requiredString("createdAt", in: object),
                updatedAt: try requiredString("updatedAt", in: object)
            )
        }
    }

    static func parsePublishUpsertResponse(_ data: Data) throws -> GeoJSONPublishUpsertResponse {
        try parseObject(data, label: "publish upsert") { object in
            GeoJSONPublishUpsertResponse(
                publishedDocumentID: try requiredString("publishedDocumentId", in: object),
                sourceDocumentID: try requiredString("sourceDocumentId", in: object),
                sourceVersion: try requiredInt("sourceVersion", in: object),
                slug: try requiredString("slug", in: object),
                visibility: try requiredEnum("visibility", in: object),
                created: try requiredBool("created", in: object)
            )
        }
    }

    static func parsePublishedDocumentListResponse(_ data: Data) throws -> GeoJSONPublishedDocumentListResponse {
        try parseObject(data, label: "published document list") { object in
            let documents = try requiredArray("documents", in: object).map { item in
                let object = try dictionary(item, label: "published document list item")
                return GeoJSONPublishedDocumentListItem(
                    slug: try requiredString("slug", in: object),
                    title: try requiredString("title", in: object),
                    description: optionalStringOrBlank("description", in: object),
                    sizeBytes: try requiredInt64("sizeBytes", in: object),
                    bbox: GeoJSONBoundingBox(jsonValue: object["bbox"]),
                    centroid: GeoJSONCoordinate(jsonValue: object["centroid"]),
                    createdAt: try requiredString("createdAt", in: object),
                    updatedAt: try requiredString("updatedAt", in: object),
                    author: try optionalPublishedAuthor(in: object)
                )
            }
            return GeoJSONPublishedDocumentListResponse(
                documents: documents,
                limit: try requiredInt("limit", in: object),
                offset: try requiredInt("offset", in: object)
            )
        }
    }

    static func parsePublishedDocumentDetail(_ data: Data) throws -> GeoJSONPublishedDocumentDetail {
        try parseObject(data, label: "published document detail") { object in
            GeoJSONPublishedDocumentDetail(
                slug: try requiredString("slug", in: object),
                title: try requiredString("title", in: object),
                description: optionalStringOrBlank("description", in: object),
                sizeBytes: try requiredInt64("sizeBytes", in: object),
                bbox: GeoJSONBoundingBox(jsonValue: object["bbox"]),
                centroid: GeoJSONCoordinate(jsonValue: object["centroid"]),
                visibility: try optionalEnum("visibility", in: object),
                moderationStatus: optionalString("moderationStatus", in: object),
                reportCount: optionalInt("reportCount", in: object),
                createdAt: optionalString("createdAt", in: object),
                updatedAt: optionalString("updatedAt", in: object),
                geoJSON: try publishedDetailGeoJSONString(in: object),
                author: try optionalPublishedAuthor(in: object)
            )
        }
    }

    static func parsePublishedReportResponse(_ data: Data) throws -> GeoJSONPublishedReportResponse {
        try parseObject(data, label: "published report response") { object in
            GeoJSONPublishedReportResponse(
                reported: try requiredBool("reported", in: object),
                updatedExisting: try requiredBool("updatedExisting", in: object),
                moderationStatus: try requiredString("moderationStatus", in: object),
                reportCount: try requiredInt("reportCount", in: object)
            )
        }
    }

    static func string(from data: Data, label: String) throws -> String {
        guard let string = String(data: data, encoding: .utf8) else {
            throw GeoJSONHTTPTransport.parsingFailure(
                message: "Failed to decode \(label) response as UTF-8",
                responseBody: data,
                underlying: GeoJSONParsingError.invalidUTF8
            )
        }
        return string
    }

    static func data(_ jsonObject: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: jsonObject)
    }

    static func double(_ value: Any) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }

    private static func parseObject<T>(
        _ data: Data,
        label: String,
        parser: ([String: Any]) throws -> T
    ) throws -> T {
        do {
            let rawObject = try JSONSerialization.jsonObject(with: data)
            let object = try dictionary(rawObject, label: label)
            return try parser(object)
        } catch let error as GeoJSONHTTPError {
            throw error
        } catch {
            throw GeoJSONHTTPTransport.parsingFailure(
                message: "Failed to parse \(label) response",
                responseBody: data,
                underlying: error
            )
        }
    }

    private static func requiredGeoJSONString(in object: [String: Any], keys: [String]) throws -> String {
        for key in keys {
            if let value = object[key] {
                return try jsonString(from: value, label: key)
            }
        }
        throw GeoJSONParsingError.missingField(keys.joined(separator: ","))
    }

    private static func publishedDetailGeoJSONString(in object: [String: Any]) throws -> String {
        for key in ["geoJson", "geojson", "featureCollection"] {
            if let value = object[key] {
                return try jsonString(from: value, label: key)
            }
        }

        if optionalStringOrBlank("type", in: object) == "FeatureCollection" {
            return try string(from: data(object), label: "published document detail GeoJSON")
        }

        throw GeoJSONParsingError.invalidGeoJSONPayload
    }

    private static func jsonString(from value: Any, label: String) throws -> String {
        if let string = value as? String, !string.isEmpty {
            return string
        }
        if JSONSerialization.isValidJSONObject(value) {
            return try string(from: data(value), label: label)
        }
        throw GeoJSONParsingError.invalidGeoJSONPayload
    }

    private static func dictionary(_ value: Any, label: String) throws -> [String: Any] {
        guard let dictionary = value as? [String: Any] else {
            throw GeoJSONParsingError.invalidObject(label)
        }
        return dictionary
    }

    private static func optionalStringSet(_ key: String, in object: [String: Any]) -> Set<String> {
        let values = object[key] as? [String] ?? []
        return Set(values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        })
    }

    private static func requiredArray(_ key: String, in object: [String: Any]) throws -> [Any] {
        guard let array = object[key] as? [Any] else {
            throw GeoJSONParsingError.missingField(key)
        }
        return array
    }

    private static func optionalPublishedAuthor(
        in object: [String: Any]
    ) throws -> GeoJSONPublishedAuthor? {
        guard let rawAuthor = object["author"],
              !(rawAuthor is NSNull) else {
            return nil
        }
        let author = try dictionary(rawAuthor, label: "published document author")
        return GeoJSONPublishedAuthor(
            userID: try requiredString("userId", in: author),
            username: optionalString("username", in: author),
            displayName: optionalString("displayName", in: author),
            avatarPath: optionalString("avatarPath", in: author)
        )
    }

    private static func requiredString(_ key: String, in object: [String: Any]) throws -> String {
        guard let value = object[key] as? String else {
            throw GeoJSONParsingError.missingField(key)
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GeoJSONParsingError.blankField(key)
        }
        return trimmed
    }

    private static func optionalString(_ key: String, in object: [String: Any]) -> String? {
        guard let value = object[key] as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func optionalStringOrBlank(_ key: String, in object: [String: Any]) -> String {
        optionalString(key, in: object) ?? ""
    }

    private static func requiredInt(_ key: String, in object: [String: Any]) throws -> Int {
        if let number = object[key] as? NSNumber {
            return number.intValue
        }
        throw GeoJSONParsingError.missingField(key)
    }

    private static func optionalInt(_ key: String, in object: [String: Any]) -> Int? {
        if let number = object[key] as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private static func requiredInt64(_ key: String, in object: [String: Any]) throws -> Int64 {
        if let number = object[key] as? NSNumber {
            return number.int64Value
        }
        throw GeoJSONParsingError.missingField(key)
    }

    private static func requiredBool(_ key: String, in object: [String: Any]) throws -> Bool {
        if let number = object[key] as? NSNumber {
            return number.boolValue
        }
        throw GeoJSONParsingError.missingField(key)
    }

    private static func requiredEnum<T: RawRepresentable>(_ key: String, in object: [String: Any]) throws -> T where T.RawValue == String {
        let value = try requiredString(key, in: object)
        guard let parsed = T(rawValue: value) else {
            throw GeoJSONParsingError.invalidEnumValue(key, value)
        }
        return parsed
    }

    private static func optionalEnum<T: RawRepresentable>(_ key: String, in object: [String: Any]) throws -> T? where T.RawValue == String {
        guard let value = optionalString(key, in: object) else {
            return nil
        }
        guard let parsed = T(rawValue: value) else {
            throw GeoJSONParsingError.invalidEnumValue(key, value)
        }
        return parsed
    }
}

enum GeoJSONModelValidationError: Error, Equatable {
    case invalidPublishMetadataPatchRequest
    case invalidPublishedListLimit(Int)
    case invalidPublishedListOffset(Int)
}

private enum GeoJSONParsingError: Error {
    case invalidUTF8
    case invalidObject(String)
    case missingField(String)
    case blankField(String)
    case invalidEnumValue(String, String)
    case invalidGeoJSONPayload
}
