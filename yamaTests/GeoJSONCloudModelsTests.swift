import Foundation
import Testing
@testable import yama

struct GeoJSONCloudModelsTests {

    @Test func boundingBoxFormatsQueryAndList() {
        let bbox = GeoJSONBoundingBox(minLongitude: 149.0, minLatitude: -35.0, maxLongitude: 149.5, maxLatitude: -34.5)

        #expect(bbox.toQueryValue() == "149,-35,149.5,-34.5")
        #expect(bbox.toList() == [149.0, -35.0, 149.5, -34.5])
    }

    @Test func coordinateFormatsList() {
        let coordinate = GeoJSONCoordinate(longitude: 149.1, latitude: -35.1)

        #expect(coordinate.toList() == [149.1, -35.1])
    }

    @Test func publishPatchRequestRequiresAtLeastOneField() {
        #expect(throws: GeoJSONModelValidationError.invalidPublishMetadataPatchRequest) {
            _ = try GeoJSONPublishMetadataPatchRequest()
        }
    }

    @Test func publishedListQueryValidatesBounds() {
        #expect(throws: GeoJSONModelValidationError.invalidPublishedListLimit(0)) {
            _ = try GeoJSONPublishedListQuery(limit: 0)
        }
        #expect(throws: GeoJSONModelValidationError.invalidPublishedListOffset(-1)) {
            _ = try GeoJSONPublishedListQuery(offset: -1)
        }
    }

    @Test func parsePrivateDocumentListResponse() throws {
        let response = try GeoJSONModelParser.parsePrivateDocumentListResponse(Data("""
        {
          "documents": [
            {
              "documentId": "doc-1",
              "ownerUserId": "user-1",
              "name": "Map One",
              "version": 3,
              "permission": "manager",
              "restrictions": ["copy", "future-capability"],
              "sizeBytes": 123,
              "createdAt": "2026-06-15T00:00:00Z",
              "updatedAt": "2026-06-16T00:00:00Z",
              "publishedSlug": "map-one",
              "bbox": [149.0, -35.0, 149.5, -34.5],
              "centroid": [149.2, -34.9]
            }
          ]
        }
        """.utf8))

        #expect(response.documents == [
            GeoJSONPrivateDocumentListItem(
                documentID: "doc-1",
                ownerUserID: "user-1",
                name: "Map One",
                version: 3,
                permission: .manager,
                restrictions: ["copy", "future-capability"],
                sizeBytes: 123,
                createdAt: "2026-06-15T00:00:00Z",
                updatedAt: "2026-06-16T00:00:00Z",
                publishedSlug: "map-one",
                bbox: GeoJSONBoundingBox(minLongitude: 149.0, minLatitude: -35.0, maxLongitude: 149.5, maxLatitude: -34.5),
                centroid: GeoJSONCoordinate(longitude: 149.2, latitude: -34.9)
            )
        ])
    }

    @Test func parsePrivateDocumentDetailExtractsGeoJSON() throws {
        let response = try GeoJSONModelParser.parsePrivateDocumentDetail(Data("""
        {
          "documentId": "doc-1",
          "owner": {
            "userId": "user-2",
            "username": "mountain_user",
            "displayName": "Mountain User",
            "avatarPath": "user-2/avatar.webp"
          },
          "name": "Map One",
          "version": 3,
          "permission": "viewer",
          "restrictions": ["copy"],
          "sizeBytes": 123,
          "bbox": [149.0, -35.0, 149.5, -34.5],
          "centroid": [149.2, -34.9],
          "createdAt": "2026-06-15T00:00:00Z",
          "updatedAt": "2026-06-16T00:00:00Z",
          "publishedSlug": "map-one",
          "geojson": {
            "type": "FeatureCollection",
            "features": []
          }
        }
        """.utf8))

        #expect(response.documentID == "doc-1")
        #expect(response.owner.userID == "user-2")
        #expect(response.owner.username == "mountain_user")
        #expect(response.owner.displayName == "Mountain User")
        #expect(response.owner.avatarPath == "user-2/avatar.webp")
        #expect(response.permission == .viewer)
        #expect(response.restrictions == [geoJSONDocumentRestrictionCopy])
        #expect(response.bbox == GeoJSONBoundingBox(minLongitude: 149.0, minLatitude: -35.0, maxLongitude: 149.5, maxLatitude: -34.5))
        #expect(response.centroid == GeoJSONCoordinate(longitude: 149.2, latitude: -34.9))
        #expect(response.geoJSON == "{\"type\":\"FeatureCollection\",\"features\":[]}")
    }

    @Test func parsePublishMetadataAndUpsertResponse() throws {
        let metadata = try GeoJSONModelParser.parsePublishMetadata(Data("""
        {
          "id": "pub-1",
          "sourceDocumentId": "doc-1",
          "sourceVersion": 4,
          "userId": "user-1",
          "title": "Ridge",
          "description": "desc",
          "slug": "ridge",
          "sizeBytes": 321,
          "bbox": [149.0, -35.0, 149.5, -34.5],
          "centroid": [149.2, -34.9],
          "visibility": "public",
          "moderationStatus": "approved",
          "reportCount": 2,
          "createdAt": "2026-06-15T00:00:00Z",
          "updatedAt": "2026-06-16T00:00:00Z"
        }
        """.utf8))
        let upsert = try GeoJSONModelParser.parsePublishUpsertResponse(Data("""
        {
          "publishedDocumentId": "pub-1",
          "sourceDocumentId": "doc-1",
          "sourceVersion": 4,
          "slug": "ridge",
          "visibility": "unlisted",
          "created": false
        }
        """.utf8))

        #expect(metadata.visibility == .public)
        #expect(metadata.reportCount == 2)
        #expect(upsert.visibility == .unlisted)
        #expect(upsert.created == false)
    }

    @Test func parsePublishedListAndReportResponse() throws {
        let list = try GeoJSONModelParser.parsePublishedDocumentListResponse(Data("""
        {
          "documents": [
            {
              "slug": "ridge",
              "title": "Ridge",
              "description": "desc",
              "sizeBytes": 321,
              "bbox": [149.0, -35.0, 149.5, -34.5],
              "centroid": [149.2, -34.9],
              "createdAt": "2026-06-15T00:00:00Z",
              "updatedAt": "2026-06-16T00:00:00Z",
              "author": {
                "userId": "user-1",
                "username": "dan",
                "displayName": "Daniel",
                "avatarPath": "user-1/avatar.webp"
              }
            }
          ],
          "limit": 20,
          "offset": 0
        }
        """.utf8))
        let report = try GeoJSONModelParser.parsePublishedReportResponse(Data("""
        {
          "reported": true,
          "updatedExisting": false,
          "moderationStatus": "pending",
          "reportCount": 1
        }
        """.utf8))

        #expect(list.documents.count == 1)
        #expect(list.documents[0].author?.userID == "user-1")
        #expect(list.documents[0].author?.username == "dan")
        #expect(list.documents[0].author?.displayName == "Daniel")
        #expect(list.documents[0].author?.avatarPath == "user-1/avatar.webp")
        #expect(list.limit == 20)
        #expect(report.reported)
        #expect(report.moderationStatus == "pending")
    }

    @Test func parsePublishedDetailReadsAuthor() throws {
        let detail = try GeoJSONModelParser.parsePublishedDocumentDetail(Data("""
        {
          "slug": "ridge",
          "title": "Ridge",
          "description": "",
          "sizeBytes": 1,
          "author": {
            "userId": "user-2",
            "username": "mountain_user",
            "displayName": null,
            "avatarPath": null
          },
          "geoJson": {
            "type": "FeatureCollection",
            "features": []
          }
        }
        """.utf8))

        #expect(detail.author?.userID == "user-2")
        #expect(detail.author?.username == "mountain_user")
        #expect(detail.author?.displayName == nil)
        #expect(detail.author?.avatarPath == nil)
    }

    @Test(arguments: [
        "{\"slug\":\"ridge\",\"title\":\"Ridge\",\"description\":\"\",\"sizeBytes\":1,\"geoJson\":{\"type\":\"FeatureCollection\",\"features\":[]}}",
        "{\"slug\":\"ridge\",\"title\":\"Ridge\",\"description\":\"\",\"sizeBytes\":1,\"geojson\":{\"type\":\"FeatureCollection\",\"features\":[]}}",
        "{\"slug\":\"ridge\",\"title\":\"Ridge\",\"description\":\"\",\"sizeBytes\":1,\"featureCollection\":{\"type\":\"FeatureCollection\",\"features\":[]}}",
        "{\"slug\":\"ridge\",\"title\":\"Ridge\",\"description\":\"\",\"sizeBytes\":1,\"type\":\"FeatureCollection\",\"features\":[]}"
    ])
    func parsePublishedDetailAcceptsSupportedGeoJSONShapes(_ json: String) throws {
        let detail = try GeoJSONModelParser.parsePublishedDocumentDetail(Data(json.utf8))
        let geoJSONObject = try #require(JSONSerialization.jsonObject(with: Data(detail.geoJSON.utf8)) as? [String: Any])

        #expect(detail.slug == "ridge")
        #expect(geoJSONObject["type"] as? String == "FeatureCollection")
        #expect(geoJSONObject["features"] as? [Any] != nil)
    }

    @Test func parseFailureWrapsInvalidJSON() {
        do {
            _ = try GeoJSONModelParser.parsePrivateDocumentListResponse(Data("{".utf8))
            Issue.record("Expected parsing failure")
        } catch let error as GeoJSONHTTPError {
            switch error {
            case .parsingFailure(let message, let responseBody, _):
                #expect(message == "Failed to parse private document list response")
                #expect(responseBody == Data("{".utf8))
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-GeoJSON error: \(error)")
        }
    }
}
