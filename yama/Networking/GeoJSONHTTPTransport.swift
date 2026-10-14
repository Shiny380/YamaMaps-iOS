import Foundation

enum GeoJSONHTTPError: Error, Equatable {
    case invalidRequest(statusCode: Int, responseBody: Data)
    case unauthorized(statusCode: Int, responseBody: Data)
    case notFound(statusCode: Int, responseBody: Data)
    case conflict(statusCode: Int, responseBody: Data)
    case documentTooLarge(statusCode: Int, responseBody: Data)
    case serverFailure(statusCode: Int, responseBody: Data)
    case unexpectedResponse(statusCode: Int, responseBody: Data)
    case networkFailure(underlying: Error)
    case parsingFailure(message: String, responseBody: Data?, underlying: Error)

    static func == (lhs: GeoJSONHTTPError, rhs: GeoJSONHTTPError) -> Bool {
        switch (lhs, rhs) {
        case let (.invalidRequest(lhsStatusCode, lhsBody), .invalidRequest(rhsStatusCode, rhsBody)),
             let (.unauthorized(lhsStatusCode, lhsBody), .unauthorized(rhsStatusCode, rhsBody)),
             let (.notFound(lhsStatusCode, lhsBody), .notFound(rhsStatusCode, rhsBody)),
             let (.conflict(lhsStatusCode, lhsBody), .conflict(rhsStatusCode, rhsBody)),
             let (.documentTooLarge(lhsStatusCode, lhsBody), .documentTooLarge(rhsStatusCode, rhsBody)),
             let (.serverFailure(lhsStatusCode, lhsBody), .serverFailure(rhsStatusCode, rhsBody)),
             let (.unexpectedResponse(lhsStatusCode, lhsBody), .unexpectedResponse(rhsStatusCode, rhsBody)):
            return lhsStatusCode == rhsStatusCode && lhsBody == rhsBody
        case let (.networkFailure(lhsUnderlying), .networkFailure(rhsUnderlying)):
            return String(describing: lhsUnderlying) == String(describing: rhsUnderlying)
        case let (.parsingFailure(lhsMessage, lhsBody, lhsUnderlying), .parsingFailure(rhsMessage, rhsBody, rhsUnderlying)):
            return lhsMessage == rhsMessage
                && lhsBody == rhsBody
                && String(describing: lhsUnderlying) == String(describing: rhsUnderlying)
        default:
            return false
        }
    }
}

enum GeoJSONHTTPTransport {
    static let jsonContentType = "application/json; charset=utf-8"
    static let geoJSONContentType = "application/geo+json; charset=utf-8"

    static func execute(
        request: HTTPRequest,
        with client: SharedAuthenticatedHTTPClient
    ) async throws -> HTTPResponse {
        do {
            let response = try await client.send(request)
            guard (200 ..< 300).contains(response.statusCode) else {
                throw mapError(statusCode: response.statusCode, responseBody: response.body)
            }
            return response
        } catch let error as GeoJSONHTTPError {
            throw error
        } catch {
            throw GeoJSONHTTPError.networkFailure(underlying: error)
        }
    }

    static func parsingFailure(message: String, responseBody: Data?, underlying: Error) -> GeoJSONHTTPError {
        .parsingFailure(message: message, responseBody: responseBody, underlying: underlying)
    }

    static func mapError(statusCode: Int, responseBody: Data) -> GeoJSONHTTPError {
        switch statusCode {
        case 400:
            .invalidRequest(statusCode: statusCode, responseBody: responseBody)
        case 401:
            .unauthorized(statusCode: statusCode, responseBody: responseBody)
        case 404:
            .notFound(statusCode: statusCode, responseBody: responseBody)
        case 409:
            .conflict(statusCode: statusCode, responseBody: responseBody)
        case 413:
            .documentTooLarge(statusCode: statusCode, responseBody: responseBody)
        case 500 ..< 600:
            .serverFailure(statusCode: statusCode, responseBody: responseBody)
        default:
            .unexpectedResponse(statusCode: statusCode, responseBody: responseBody)
        }
    }
}
