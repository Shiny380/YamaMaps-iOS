import Foundation
import Testing
@testable import yama

struct GeoJSONShareLinkRoutingTests {
    private let documentID = "123E4567-E89B-12D3-A456-426614174000"

    @Test func parsesCanonicalShareLink() throws {
        let url = try #require(URL(string:
            "https://yamamaps.com/share/plan/\(documentID)?token=AbCd_123-xyz"
        ))

        #expect(
            GeoJSONShareLinkRouting.parse(url) ==
                PendingGeoJSONShareLink(documentID: documentID, token: "AbCd_123-xyz")
        )
    }

    @Test func allowsExtraQueryItemsAndDecodedToken() throws {
        let url = try #require(URL(string:
            "https://yamamaps.com/share/plan/\(documentID)?source=friend&token=token%2Fvalue"
        ))

        #expect(
            GeoJSONShareLinkRouting.parse(url) ==
                PendingGeoJSONShareLink(documentID: documentID, token: "token/value")
        )
    }

    @Test func rejectsMissingOrEmptyToken() throws {
        let missing = try #require(URL(string:
            "https://yamamaps.com/share/plan/\(documentID)"
        ))
        let empty = try #require(URL(string:
            "https://yamamaps.com/share/plan/\(documentID)?token="
        ))

        #expect(GeoJSONShareLinkRouting.parse(missing) == nil)
        #expect(GeoJSONShareLinkRouting.parse(empty) == nil)
    }

    @Test func rejectsDuplicateTokenQueryItems() throws {
        let url = try #require(URL(string:
            "https://yamamaps.com/share/plan/\(documentID)?token&token=abc"
        ))

        #expect(GeoJSONShareLinkRouting.parse(url) == nil)
    }

    @Test func rejectsWrongHostSchemePathAndDocumentID() throws {
        let candidates = [
            "http://yamamaps.com/share/plan/\(documentID)?token=abc",
            "https://api.yamamaps.com/share/plan/\(documentID)?token=abc",
            "https://yamamaps.com/plans/\(documentID)?token=abc",
            "https://yamamaps.com/share/plan/not-a-uuid?token=abc"
        ]

        for raw in candidates {
            let url = try #require(URL(string: raw))
            #expect(GeoJSONShareLinkRouting.parse(url) == nil)
        }
    }

    @Test func buildsCanonicalPublicURL() throws {
        let url = try GeoJSONShareLinkRouting.buildURL(
            documentID: documentID,
            token: "abc_def-123"
        )

        #expect(
            url.absoluteString ==
                "https://yamamaps.com/share/plan/\(documentID)?token=abc_def-123"
        )
    }

    @Test func pendingStoreRoundTripsAndClears() throws {
        let suiteName = "GeoJSONShareLinkRoutingTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = PendingGeoJSONShareLinkStore(defaults: defaults, key: "pending")
        let link = PendingGeoJSONShareLink(documentID: documentID, token: "token")

        store.save(link)
        #expect(store.load() == link)
        store.clear()
        #expect(store.load() == nil)
    }
}
