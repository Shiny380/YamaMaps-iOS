import Foundation
#if canImport(MapLibre)
import MapLibre
#endif

struct MapResourceURLRequestHandler {
    let client: SharedAuthenticatedHTTPClient

    func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = try await client.send(HTTPRequest(urlRequest: request))
        return try response.urlResponse(for: request.url)
    }
}

extension HTTPRequest {
    init(urlRequest: URLRequest) {
        self.init(
            url: urlRequest.url ?? URL(string: "about:blank")!,
            method: HTTPMethod(rawValue: urlRequest.httpMethod?.uppercased() ?? "GET") ?? .get,
            cachePolicy: HTTPCachePolicy(urlRequest.cachePolicy),
            headers: (urlRequest.allHTTPHeaderFields ?? [:]),
            body: urlRequest.httpBody
        )
    }
}

extension HTTPResponse {
    func urlResponse(for url: URL?) throws -> (Data, HTTPURLResponse) {
        guard let url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: headers
              ) else {
            throw HTTPTransportError.invalidHTTPResponse
        }
        return (body, response)
    }
}

#if canImport(MapLibre)
enum MapLibreResourceNetworkingError: Error {
    case missingHandler
}

enum MapLibreResourceNetworking {
    static func install(handler: MapResourceURLRequestHandler) {
        MapLibreAuthenticatedResourceURLProtocol.handler = handler

        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = [MapLibreAuthenticatedResourceURLProtocol.self]
        MLNNetworkConfiguration.sharedManager.sessionConfiguration = configuration
    }

    static func install(
        authRepository: any SupabaseAuthing,
        connectionMonitor: ServerConnectionMonitor?
    ) {
        install(
            handler: MapResourceURLRequestHandler(
                client: SharedAuthenticatedHTTPClient(
                    authRepository: authRepository,
                    connectionMonitor: connectionMonitor
                )
            )
        )
    }
}

final class MapLibreAuthenticatedResourceURLProtocol: URLProtocol {
    static var handler: MapResourceURLRequestHandler?

    private static let handledKey = "MapLibreAuthenticatedResourceURLProtocolHandled"
    private var loadTask: Task<Void, Never>?

    override class func canInit(with request: URLRequest) -> Bool {
        guard request.url?.scheme?.hasPrefix("http") == true else {
            return false
        }
        return URLProtocol.property(forKey: handledKey, in: request) == nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let mutableRequest = (self.request as NSURLRequest).mutableCopy() as? NSMutableURLRequest
            ?? NSMutableURLRequest(url: self.request.url ?? URL(string: "about:blank")!)
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: mutableRequest)
        let request = mutableRequest as URLRequest

        loadTask = Task {
            do {
                guard let handler = Self.handler else {
                    throw MapLibreResourceNetworkingError.missingHandler
                }
                let (data, response) = try await handler.load(request)
                guard !Task.isCancelled else { return }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !data.isEmpty {
                    client?.urlProtocol(self, didLoad: data)
                }
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                guard !Task.isCancelled else { return }
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {
        loadTask?.cancel()
        loadTask = nil
    }
}
#endif
