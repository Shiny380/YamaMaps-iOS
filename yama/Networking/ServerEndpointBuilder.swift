import Foundation

struct ServerEndpointBuilder {
    private let environmentProvider: any ServerEnvironmentProviding

    init(environmentProvider: any ServerEnvironmentProviding = RuntimeServerEnvironment.shared) {
        self.environmentProvider = environmentProvider
    }

    func onlineURL() throws -> URL {
        try environmentProvider.currentServerEnvironment().onlineURL()
    }

    func authURL() throws -> URL {
        try url(appending: "/auth")
    }

    func authPasswordlessStartURL() throws -> URL {
        try authURL(path: "/signinup/code")
    }

    func authPasswordlessVerifyURL() throws -> URL {
        try authURL(path: "/signinup/code/consume")
    }

    func authThirdPartySignInUpURL() throws -> URL {
        try authURL(path: "/signinup")
    }

    func authSessionRefreshURL() throws -> URL {
        try authURL(path: "/session/refresh")
    }

    func authSignOutURL() throws -> URL {
        try authURL(path: "/signout")
    }

    func availableRegionsURL() throws -> URL {
        try url(appending: "/available_regions")
    }

    func baseStylesURL(id _: String) throws -> URL {
        try url(appending: mapAPIPathPrefix() + "/styles.json")
    }

    func styleURL(id: String) throws -> URL {
        try url(appending: mapAPIPathPrefix() + "/styles/\(id)/style.json")
    }

    func filteredStyleURL(styleID: String, selectedSourceIDs: [String]) throws -> URL {
        let baseURLString = try url(appending: "/be/filteredstyle/\(styleID)").absoluteString
        guard !selectedSourceIDs.isEmpty else {
            guard let url = URL(string: baseURLString) else {
                throw ServerEnvironmentError.invalidServerURL
            }
            return url
        }

        let query = selectedSourceIDs
            .map { "source=" + Self.encodeQueryValue($0) }
            .joined(separator: "&")
        guard let url = URL(string: baseURLString + "?" + query) else {
            throw ServerEnvironmentError.invalidServerURL
        }
        return url
    }

    func feedbackSubmitURL() throws -> URL {
        try url(appending: "/be/feedback/submit")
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

    private func authURL(path: String) throws -> URL {
        try url(appending: "/auth" + path)
    }

    private func url(appending path: String) throws -> URL {
        try onlineURL().appending(path: path.dropFirst())
    }

    private func mapAPIPathPrefix() -> String {
        "/tiles"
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
