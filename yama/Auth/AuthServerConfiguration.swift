import Foundation

protocol AuthServerConfigProviding: ServerBaseURLProviding {}

struct BundleAuthServerConfigProvider: AuthServerConfigProviding {
    private let provider: BundleServerBaseURLProvider

    init(bundle: Bundle = .main) {
        self.provider = BundleServerBaseURLProvider(bundle: bundle)
    }

    var serverURL: String? {
        provider.serverURL
    }
}

enum AuthServerConfigurationError: Error, Equatable {
    case blankServerURL
    case invalidServerURL
}

private struct StaticServerEnvironmentProvider: ServerEnvironmentProviding {
    private let configProvider: any AuthServerConfigProviding

    init(configProvider: any AuthServerConfigProviding) {
        self.configProvider = configProvider
    }

    func currentServerEnvironment() throws -> ServerEnvironment {
        try ServerEnvironment(serverURL: configProvider.serverURL ?? "")
    }
}

struct AuthServerConfiguration {
    private let endpointBuilder: ServerEndpointBuilder

    init(configProvider: any AuthServerConfigProviding) {
        self.endpointBuilder = ServerEndpointBuilder(
            environmentProvider: StaticServerEnvironmentProvider(configProvider: configProvider)
        )
    }

    init(environmentProvider: any ServerEnvironmentProviding = RuntimeServerEnvironment.shared) {
        self.endpointBuilder = ServerEndpointBuilder(environmentProvider: environmentProvider)
    }

    func authSignInUpURL() throws -> URL {
        try mapErrors { try endpointBuilder.authThirdPartySignInUpURL() }
    }

    func authPasswordlessStartURL() throws -> URL {
        try mapErrors { try endpointBuilder.authPasswordlessStartURL() }
    }

    func authPasswordlessVerifyURL() throws -> URL {
        try mapErrors { try endpointBuilder.authPasswordlessVerifyURL() }
    }

    func authSignOutURL() throws -> URL {
        try mapErrors { try endpointBuilder.authSignOutURL() }
    }

    private func mapErrors(_ operation: () throws -> URL) throws -> URL {
        do {
            return try operation()
        } catch let error as ServerEnvironmentError {
            switch error {
            case .blankServerURL:
                throw AuthServerConfigurationError.blankServerURL
            case .invalidServerURL:
                throw AuthServerConfigurationError.invalidServerURL
            }
        } catch {
            throw AuthServerConfigurationError.invalidServerURL
        }
    }
}
