import Foundation
@testable import yama

struct StubAuthConfigProvider: AuthServerConfigProviding {
    let serverURL: String?
}

struct StubServerBaseURLProvider: ServerBaseURLProviding {
    let serverURL: String?
}

final class StubAuthRequestPerformer: AuthRequestPerforming {
    struct Call: Equatable {
        let url: URL
        let headers: [String: String]
        let body: Data
    }

    let result: Result<AuthHTTPResponse, Error>
    private(set) var calls: [Call] = []

    init(response: AuthHTTPResponse) {
        self.result = .success(response)
    }

    init(result: Result<AuthHTTPResponse, Error>) {
        self.result = result
    }

    func post(url: URL, headers: [String : String], body: Data) async throws -> AuthHTTPResponse {
        calls.append(Call(url: url, headers: headers, body: body))
        return try result.get()
    }
}
