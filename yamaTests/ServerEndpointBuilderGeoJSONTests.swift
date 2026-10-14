import Foundation
import Testing
@testable import yama

@MainActor
struct ServerEndpointBuilderGeoJSONTests {

    @Test func buildsPrivateGeoJSONRoutes() throws {
        let endpoints = makeEndpoints()

        #expect(try endpoints.geoJSONPrivateListURL().absoluteString == "https://example.com/v1/be/geojson/list")
        #expect(try endpoints.geoJSONPrivateCreateURL().absoluteString == "https://example.com/v1/be/geojson")
        #expect(try endpoints.geoJSONPrivateDocumentURL(documentID: "doc-1").absoluteString == "https://example.com/v1/be/geojson/doc-1")
        #expect(try endpoints.geoJSONPrivateDocumentDownloadURL(documentID: "doc-1").absoluteString == "https://example.com/v1/be/geojson/doc-1/geojson")
        #expect(try endpoints.geoJSONPublishURL(documentID: "doc-1").absoluteString == "https://example.com/v1/be/geojson/doc-1/publish")
        #expect(try endpoints.geoJSONDocumentShareLinksURL(documentID: "doc-1").absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links")
        #expect(try endpoints.geoJSONDocumentShareLinkURL(documentID: "doc-1", linkID: "link-1").absoluteString == "https://example.com/v1/be/geojson/doc-1/share-links/link-1")
    }

    @Test func buildsPublishedGeoJSONRoutes() throws {
        let endpoints = makeEndpoints()

        #expect(try endpoints.publishedGeoJSONDetailURL(slug: "ridge-track").absoluteString == "https://example.com/v1/be/published/geojson/ridge-track")
        #expect(try endpoints.publishedGeoJSONDownloadURL(slug: "ridge-track").absoluteString == "https://example.com/v1/be/published/geojson/ridge-track/geojson")
        #expect(try endpoints.publishedGeoJSONReportURL(slug: "ridge-track").absoluteString == "https://example.com/v1/be/published/geojson/ridge-track/report")
    }

    @Test func buildsPublishedGeoJSONListURLWithoutQueryValues() throws {
        let endpoints = makeEndpoints()

        #expect(try endpoints.publishedGeoJSONListURL().absoluteString == "https://example.com/v1/be/published/geojson")
    }

    @Test func buildsPublishedGeoJSONListURLWithFullQuery() throws {
        let endpoints = makeEndpoints()

        #expect(
            try endpoints.publishedGeoJSONListURL(
                title: "Ridge run",
                bbox: "149.0,-35.0,149.5,-34.5",
                limit: 25,
                offset: 50
            ).absoluteString
                == "https://example.com/v1/be/published/geojson?title=Ridge+run&bbox=149.0%2C-35.0%2C149.5%2C-34.5&limit=25&offset=50"
        )
    }

    @Test func omitsBlankPublishedGeoJSONListQueryValues() throws {
        let endpoints = makeEndpoints()

        #expect(
            try endpoints.publishedGeoJSONListURL(
                title: "   ",
                bbox: "",
                limit: nil,
                offset: nil
            ).absoluteString
                == "https://example.com/v1/be/published/geojson"
        )
    }

    @Test func encodesPublishedGeoJSONListQueryValuesSafely() throws {
        let endpoints = makeEndpoints()

        #expect(
            try endpoints.publishedGeoJSONListURL(
                title: "roads & tracks",
                bbox: "149.0,-35.0,149.5,-34.5"
            ).absoluteString
                == "https://example.com/v1/be/published/geojson?title=roads+%26+tracks&bbox=149.0%2C-35.0%2C149.5%2C-34.5"
        )
    }

    private func makeEndpoints() -> ServerEndpointBuilder {
        ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
            allowsRuntimeOverride: true
        ))
    }
}
