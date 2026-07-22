import Foundation

protocol ServerBaseURLProviding {
    var serverURL: String? { get }
}

protocol DebugBuildFlagProviding {
    var isDebugBuild: Bool { get }
}

struct BundleServerBaseURLProvider: ServerBaseURLProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var serverURL: String? {
        bundle.object(forInfoDictionaryKey: "SERVER_URL") as? String
    }
}

struct BundleDebugBuildFlagProvider: DebugBuildFlagProviding {
    private let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    var isDebugBuild: Bool {
        let rawValue = (bundle.object(forInfoDictionaryKey: "DEBUG_BUILD") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        switch rawValue {
        case "1", "yes", "true":
            return true
        default:
            return false
        }
    }
}

enum ServerEnvironmentError: Error, Equatable {
    case blankServerURL
    case invalidServerURL
}

struct ServerEnvironment: Equatable, Sendable {
    let normalizedBaseURLString: String

    init(serverURL: String) throws {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ServerEnvironmentError.blankServerURL
        }

        let normalized = trimmed.replacingOccurrences(
            of: #"/+$"#,
            with: "",
            options: .regularExpression
        )
        guard let components = URLComponents(string: normalized),
              let scheme = components.scheme,
              let host = components.host,
              !scheme.isEmpty,
              !host.isEmpty,
              components.query == nil,
              components.fragment == nil else {
            throw ServerEnvironmentError.invalidServerURL
        }

        self.normalizedBaseURLString = normalized
    }

    func url(appending path: String) throws -> URL {
        guard let url = URL(string: normalizedBaseURLString + path) else {
            throw ServerEnvironmentError.invalidServerURL
        }
        return url
    }

    func onlineURL() throws -> URL {
        try url(appending: "/v1")
    }
}

protocol ServerEnvironmentProviding {
    func currentServerEnvironment() throws -> ServerEnvironment
}

final class RuntimeServerEnvironment: ServerEnvironmentProviding {
    static let shared = RuntimeServerEnvironment()

    private(set) var debugOverrideBaseURLString: String?

    private let configProvider: any ServerBaseURLProviding
    private let allowsRuntimeOverride: Bool

    var isRuntimeOverrideEnabled: Bool {
        allowsRuntimeOverride
    }

    init(
        configProvider: any ServerBaseURLProviding = BundleServerBaseURLProvider(),
        allowsRuntimeOverride: Bool? = nil,
        debugBuildFlagProvider: any DebugBuildFlagProviding = BundleDebugBuildFlagProvider()
    ) {
        self.configProvider = configProvider
        self.allowsRuntimeOverride = allowsRuntimeOverride ?? debugBuildFlagProvider.isDebugBuild
    }

    func currentServerEnvironment() throws -> ServerEnvironment {
        if let debugOverrideBaseURLString {
            return try ServerEnvironment(serverURL: debugOverrideBaseURLString)
        }

        return try ServerEnvironment(serverURL: configProvider.serverURL ?? "")
    }

    func currentServerBaseURLString() throws -> String {
        try currentServerEnvironment().normalizedBaseURLString
    }

    func applyDebugOverride(_ serverURL: String?) throws {
        guard allowsRuntimeOverride else {
            debugOverrideBaseURLString = nil
            return
        }

        let trimmed = serverURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            debugOverrideBaseURLString = nil
            return
        }

        debugOverrideBaseURLString = try ServerEnvironment(serverURL: trimmed).normalizedBaseURLString
    }

    func resetDebugOverride() {
        debugOverrideBaseURLString = nil
    }

    func isValidServerBaseURL(_ serverURL: String) -> Bool {
        (try? ServerEnvironment(serverURL: serverURL)) != nil
    }

}
