import Foundation

enum ActivityHTTPError: Error, Equatable {
    case invalidRequest(statusCode: Int, responseBody: Data)
    case unauthorized(statusCode: Int, responseBody: Data)
    case entitlementRequired(statusCode: Int, responseBody: Data)
    case notFound(statusCode: Int, responseBody: Data)
    case contentConflict(statusCode: Int, responseBody: Data)
    case activityTooLarge(statusCode: Int, responseBody: Data)
    case serverFailure(statusCode: Int, responseBody: Data)
    case unexpectedResponse(statusCode: Int, responseBody: Data)
    case networkFailure(underlying: Error)
    case parsingFailure(message: String, responseBody: Data?, underlying: Error)

    static func == (lhs: ActivityHTTPError, rhs: ActivityHTTPError) -> Bool {
        switch (lhs, rhs) {
        case let (.invalidRequest(a, x), .invalidRequest(b, y)), let (.unauthorized(a, x), .unauthorized(b, y)),
             let (.entitlementRequired(a, x), .entitlementRequired(b, y)), let (.notFound(a, x), .notFound(b, y)),
             let (.contentConflict(a, x), .contentConflict(b, y)), let (.activityTooLarge(a, x), .activityTooLarge(b, y)),
             let (.serverFailure(a, x), .serverFailure(b, y)), let (.unexpectedResponse(a, x), .unexpectedResponse(b, y)):
            a == b && x == y
        case let (.networkFailure(a), .networkFailure(b)):
            String(describing: a) == String(describing: b)
        case let (.parsingFailure(a, x, u), .parsingFailure(b, y, v)):
            a == b && x == y && String(describing: u) == String(describing: v)
        default:
            false
        }
    }
}

func activityRestoreFailureMessage(_ error: Error) -> String {
    activityCloudFailureMessage(error, operation: "restore")
}

func activityOpenFailureMessage(_ error: Error) -> String {
    activityCloudFailureMessage(error, operation: "open")
}

private func activityCloudFailureMessage(_ error: Error, operation: String) -> String {
    if let error = error as? ActivityHTTPError {
        switch error {
        case .unauthorized:
            return "Sign in again, then \(operation) this activity."
        case .notFound:
            return "Cloud activity no longer exists."
        case .networkFailure:
            return "Couldn't reach server. Check connection and try again."
        case .serverFailure:
            return "Server couldn't \(operation) this activity. Try again later."
        case .parsingFailure:
            return "Server returned an invalid activity file."
        case .entitlementRequired, .invalidRequest, .contentConflict, .activityTooLarge, .unexpectedResponse:
            return "Server rejected this activity \(operation)."
        }
    }

    if let error = error as? RecordingGPXRepositoryError {
        switch error {
        case .invalidGPXFile:
            return "Cloud activity contains an invalid GPX file."
        case .emptyActivityTitle:
            return "Cloud activity has no title."
        case .noValidTrackPoints:
            return "Cloud activity has no valid track points."
        case .noAvailableRegionContainsRoute:
            return "Cloud activity is outside available regions."
        case .recordingNotWritableForCurrentUser:
            return operation == "restore"
                ? "Couldn't save activity for current account."
                : "Couldn't open activity for current account."
        }
    }

    return "Couldn't \(operation) activity."
}

enum ActivityHTTPTransport {
    static let gpxContentType = "application/gpx+xml"

    static func execute(request: HTTPRequest, with client: SharedAuthenticatedHTTPClient) async throws -> HTTPResponse {
        do {
            let response = try await client.send(request)
            guard (200 ..< 300).contains(response.statusCode) else {
                throw mapError(statusCode: response.statusCode, responseBody: response.body)
            }
            return response
        } catch let error as ActivityHTTPError {
            throw error
        } catch {
            throw ActivityHTTPError.networkFailure(underlying: error)
        }
    }

    static func mapError(statusCode: Int, responseBody: Data) -> ActivityHTTPError {
        switch statusCode {
        case 400: .invalidRequest(statusCode: statusCode, responseBody: responseBody)
        case 401: .unauthorized(statusCode: statusCode, responseBody: responseBody)
        case 402, 403: .entitlementRequired(statusCode: statusCode, responseBody: responseBody)
        case 404: .notFound(statusCode: statusCode, responseBody: responseBody)
        case 409: .contentConflict(statusCode: statusCode, responseBody: responseBody)
        case 413: .activityTooLarge(statusCode: statusCode, responseBody: responseBody)
        case 500 ..< 600: .serverFailure(statusCode: statusCode, responseBody: responseBody)
        default: .unexpectedResponse(statusCode: statusCode, responseBody: responseBody)
        }
    }
}

struct ActivityCloudUpsertResponse: Codable, Equatable, Sendable {
    let activityID: String
    let version: Int
    let created: Bool

    enum CodingKeys: String, CodingKey {
        case activityID = "activityId"
        case version, created
    }
}

struct ActivityCloudSummary: Codable, Equatable, Sendable {
    let activityID: String
    let name: String
    let version: Int
    let sizeBytes: Int64
    let startedAt: String?
    let endedAt: String?
    let bbox: GeoJSONBoundingBox?
    let centroid: GeoJSONCoordinate?
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case activityID = "activityId"
        case name, version, sizeBytes, startedAt, endedAt, bbox, centroid, createdAt, updatedAt
    }

    init(
        activityID: String,
        name: String,
        version: Int,
        sizeBytes: Int64,
        startedAt: String? = nil,
        endedAt: String? = nil,
        bbox: GeoJSONBoundingBox? = nil,
        centroid: GeoJSONCoordinate? = nil,
        createdAt: String,
        updatedAt: String
    ) {
        self.activityID = activityID
        self.name = name
        self.version = version
        self.sizeBytes = sizeBytes
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.bbox = bbox
        self.centroid = centroid
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activityID = try container.decode(String.self, forKey: .activityID)
        name = try container.decode(String.self, forKey: .name)
        version = try container.decode(Int.self, forKey: .version)
        sizeBytes = try container.decode(Int64.self, forKey: .sizeBytes)
        startedAt = try container.decodeIfPresent(String.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(String.self, forKey: .endedAt)
        createdAt = try container.decode(String.self, forKey: .createdAt)
        updatedAt = try container.decode(String.self, forKey: .updatedAt)
        bbox = try Self.decodeBoundingBox(container, key: .bbox)
        centroid = try Self.decodeCoordinate(container, key: .centroid)
    }

    private static func decodeBoundingBox(_ container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> GeoJSONBoundingBox? {
        guard let values = try container.decodeIfPresent([Double].self, forKey: key), values.count == 4 else { return nil }
        return GeoJSONBoundingBox(minLongitude: values[0], minLatitude: values[1], maxLongitude: values[2], maxLatitude: values[3])
    }

    private static func decodeCoordinate(_ container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> GeoJSONCoordinate? {
        guard let values = try container.decodeIfPresent([Double].self, forKey: key), values.count == 2 else { return nil }
        return GeoJSONCoordinate(longitude: values[0], latitude: values[1])
    }
}

struct ActivityCloudListResponse: Decodable, Equatable, Sendable {
    let activities: [ActivityCloudSummary]
}
