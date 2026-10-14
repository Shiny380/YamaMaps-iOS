import Foundation
import Testing
@testable import yama

@MainActor
struct CanvasPersistenceTests {
    @Test func decodeSavedCanvasesReadsLegacyEntriesWithoutNotes() throws {
        let decoded = try decodeSavedCanvases(
            """
            [
              {
                "id": "canvas-1",
                "userId": "user-1",
                "regionId": "region-1",
                "name": "Legacy canvas",
                "createdAtEpochMs": 10,
                "updatedAtEpochMs": 20,
                "drawings": []
              }
            ]
            """
        )

        let canvas = try #require(decoded.first)
        #expect(canvas.name == "Legacy canvas")
        #expect(canvas.notes == "")
        #expect(canvas.info == CanvasInfo(title: "Legacy canvas", notes: ""))
        #expect(canvas.cloud == SavedCanvasCloudState())
        #expect(canvas.publish == SavedCanvasPublishState())
    }

    @Test func encodeSavedCanvasesRoundTripsNotesThroughInfoPayload() throws {
        let encoded = try encodeSavedCanvases([
            SavedCanvas(
                id: "canvas-2",
                userID: "user-1",
                regionID: "region-9",
                info: CanvasInfo(title: "Survey A", notes: "ridge line and creek"),
                createdAtEpochMilliseconds: 100,
                updatedAtEpochMilliseconds: 200,
                drawings: []
            )
        ])

        let decoded = try decodeSavedCanvases(encoded)
        let canvas = try #require(decoded.first)
        #expect(canvas.name == "Survey A")
        #expect(canvas.notes == "ridge line and creek")
        #expect(encoded.contains("\"info\""))
    }

    @Test func encodeSavedCanvasesRoundTripsCloudAndPublishState() throws {
        let encoded = try encodeSavedCanvases([
            SavedCanvas(
                id: "canvas-cloud",
                userID: "user-1",
                regionID: "region-7",
                info: CanvasInfo(title: "Cloud canvas", notes: "synced"),
                createdAtEpochMilliseconds: 10,
                updatedAtEpochMilliseconds: 20,
                drawings: [],
                cloud: SavedCanvasCloudState(
                    syncEnabled: true,
                    cloudDocumentID: "doc-1",
                    cloudVersion: 4,
                    cloudSizeBytes: 2048,
                    ownerUserID: "owner-1",
                    owner: GeoJSONDocumentMemberUser(
                        userID: "owner-1",
                        username: "dan",
                        displayName: "Daniel",
                        avatarPath: "owner-1/avatar.webp"
                    ),
                    permission: .editor,
                    restrictions: ["copy", "future-capability"],
                    shareToken: "share-token",
                    directPermission: .viewer,
                    cloudSyncDirty: true,
                    syncStatus: .dirty,
                    syncErrorCode: .tooLarge,
                    syncErrorMessage: "Too large",
                    lastSyncAttemptAtEpochMilliseconds: 30,
                    lastSyncSucceededAtEpochMilliseconds: 25,
                    deleteState: .none,
                    restorableCloudDocumentID: nil,
                    deletedAtEpochMilliseconds: 40
                ),
                publish: SavedCanvasPublishState(
                    publishedDocumentID: "pub-1",
                    publishedSlug: "ridge-line",
                    publishedTitle: "Ridge line",
                    publishedDescription: "Shared survey",
                    publishedVisibility: .public,
                    publishedModerationStatus: "approved",
                    publishedSourceVersion: 4,
                    publishedSizeBytes: 1024,
                    publishedBoundingBox: GeoJSONBoundingBox(
                        minLongitude: 148.0,
                        minLatitude: -35.0,
                        maxLongitude: 149.0,
                        maxLatitude: -34.0
                    ),
                    publishedCentroid: GeoJSONCoordinate(longitude: 148.5, latitude: -34.5),
                    publishedReportCount: 2,
                    publishedCreatedAt: "2025-01-01T00:00:00Z",
                    publishedUpdatedAt: "2025-01-02T00:00:00Z"
                )
            )
        ])

        let canvas = try #require(try decodeSavedCanvases(encoded).first)
        #expect(canvas.cloud.syncEnabled)
        #expect(canvas.cloud.cloudDocumentID == "doc-1")
        #expect(canvas.cloud.ownerUserID == "owner-1")
        #expect(canvas.cloud.owner?.username == "dan")
        #expect(canvas.cloud.owner?.displayName == "Daniel")
        #expect(canvas.cloud.owner?.avatarPath == "owner-1/avatar.webp")
        #expect(canvas.cloud.shareToken == "share-token")
        #expect(canvas.cloud.directPermission == .viewer)
        #expect(canvas.cloud.permission == .editor)
        #expect(canvas.cloud.restrictions == ["copy", "future-capability"])
        #expect(canvas.cloud.syncStatus == .dirty)
        #expect(canvas.publish.publishedSlug == "ridge-line")
        #expect(canvas.publish.publishedBoundingBox?.toList() == [148.0, -35.0, 149.0, -34.0])
        #expect(canvas.publish.publishedCentroid?.toList() == [148.5, -34.5])
        #expect(canvas.publish.isPublished)
        #expect(encoded.contains("\"cloud\""))
        #expect(encoded.contains("\"publish\""))
        #expect(encoded.contains("\"syncStatus\" : \"DIRTY\""))
    }

    @Test func decodeSavedCanvasesNormalizesLegacyPublishedSyncDeletion() throws {
        let encoded = try encodeSavedCanvases([
            SavedCanvas(
                id: "legacy-canvas",
                userID: "user-1",
                regionID: "region-1",
                info: CanvasInfo(title: "Legacy", notes: ""),
                createdAtEpochMilliseconds: 10,
                updatedAtEpochMilliseconds: 20,
                drawings: [],
                cloud: SavedCanvasCloudState(
                    syncEnabled: false,
                    deleteState: .softDeletedPublished,
                    restorableCloudDocumentID: "deleted-doc",
                    deletedAtEpochMilliseconds: 99
                ),
                publish: SavedCanvasPublishState(publishedDocumentID: "deleted-published")
            )
        ])

        let canvas = try #require(try decodeSavedCanvases(encoded).first)
        #expect(canvas.cloud == SavedCanvasCloudState())
        #expect(canvas.publish == SavedCanvasPublishState())
    }

    @Test func decodeSavedCanvasesDefaultsMissingNestedStateFields() throws {
        let decoded = try decodeSavedCanvases(
            """
            [
              {
                "id": "canvas-partial",
                "userId": "user-1",
                "regionId": "region-1",
                "info": {
                  "title": "Partial",
                  "notes": ""
                },
                "createdAtEpochMs": 10,
                "updatedAtEpochMs": 20,
                "drawings": [],
                "cloud": {
                  "syncEnabled": true,
                  "cloudDocumentId": "doc-2"
                },
                "publish": {
                  "publishedSlug": "partial-slug"
                }
              }
            ]
            """
        )

        let canvas = try #require(decoded.first)
        #expect(canvas.cloud.syncEnabled)
        #expect(canvas.cloud.cloudDocumentID == "doc-2")
        #expect(canvas.cloud.shareToken == nil)
        #expect(canvas.cloud.directPermission == nil)
        #expect(canvas.cloud.syncStatus == .localOnly)
        #expect(canvas.cloud.deleteState == .none)
        #expect(canvas.publish.publishedSlug == "partial-slug")
        #expect(canvas.publish.publishedBoundingBox == nil)
        #expect(canvas.publish.publishedCentroid == nil)
    }

    @Test func decodeSavedCanvasesReadsDrawingsWithoutInfo() throws {
        let encoded = """
        [
          {
            "id": "canvas-3",
            "userId": "user-1",
            "regionId": "region-1",
            "info": {
              "title": "Drawing canvas",
              "notes": ""
            },
            "createdAtEpochMs": 10,
            "updatedAtEpochMs": 20,
            "drawings": [
              {
                "id": "4",
                "featureType": "line",
                "geometry": {
                  "type": "point_list",
                  "points": [
                    { "latitude": -35.0, "longitude": 149.0 },
                    { "latitude": -35.001, "longitude": 149.001 }
                  ]
                },
                "color": {
                  "hex": "#FF3B30",
                  "displayNameOverride": null
                }
              }
            ]
          }
        ]
        """

        let decoded = try decodeSavedCanvases(encoded)
        #expect(decoded.first?.drawings.first?.info == CanvasInfo())
    }

    @Test func geometryRoundTripsCanonicalTypesThroughCanvasJSON() throws {
        let encoded = try encodeSavedCanvases([
            SavedCanvas(
                id: "canvas-4",
                userID: "user-1",
                regionID: "region-9",
                info: CanvasInfo(title: "Survey B"),
                createdAtEpochMilliseconds: 100,
                updatedAtEpochMilliseconds: 200,
                drawings: [
                    MapDrawing(
                        id: "8",
                        featureType: .rectangle,
                        geometry: .rectangle(
                            RectangleGeometry(
                                center: GeoPoint(latitude: -35.75, longitude: 148.25),
                                halfWidthMeters: 250,
                                halfHeightMeters: 125,
                                rotationDegrees: 42
                            )
                        ),
                        info: CanvasInfo(title: "Lookout", notes: "Windy spot")
                    )
                ]
            )
        ])

        let drawing = try #require(try decodeSavedCanvases(encoded).first?.drawings.first)
        #expect(drawing.info.title == "Lookout")
        #expect(drawing.geometry.rectangle?.rotationDegrees == 42)
        #expect(encoded.contains("\"rectangle\""))
    }

    @Test func loadAllSavedCanvasesFromEntriesFiltersDedupesAndSortsAcrossRegions() throws {
        let canvases = loadAllSavedCanvasesFromEntries(
            [
                "saved_canvas_region_a": try encodeSavedCanvases([
                    SavedCanvas(
                        id: "shared",
                        userID: "user-1",
                        regionID: "region-a",
                        info: CanvasInfo(title: "Older shared"),
                        createdAtEpochMilliseconds: 10,
                        updatedAtEpochMilliseconds: 100,
                        drawings: []
                    ),
                    SavedCanvas(
                        id: "ignore-other-user",
                        userID: "user-2",
                        regionID: "region-a",
                        info: CanvasInfo(title: "Other user"),
                        createdAtEpochMilliseconds: 10,
                        updatedAtEpochMilliseconds: 500,
                        drawings: []
                    )
                ]),
                "saved_canvas_region_b": try encodeSavedCanvases([
                    SavedCanvas(
                        id: "shared",
                        userID: "user-1",
                        regionID: "region-b",
                        info: CanvasInfo(title: "Newer shared"),
                        createdAtEpochMilliseconds: 10,
                        updatedAtEpochMilliseconds: 300,
                        drawings: []
                    ),
                    SavedCanvas(
                        id: "canvas-2",
                        userID: "user-1",
                        regionID: "region-c",
                        info: CanvasInfo(title: "Newest unique"),
                        createdAtEpochMilliseconds: 10,
                        updatedAtEpochMilliseconds: 400,
                        drawings: []
                    )
                ]),
                "not_a_canvas_key": try encodeSavedCanvases([
                    SavedCanvas(
                        id: "ignored",
                        userID: "user-1",
                        regionID: "region-z",
                        info: CanvasInfo(title: "Ignored key"),
                        createdAtEpochMilliseconds: 10,
                        updatedAtEpochMilliseconds: 999,
                        drawings: []
                    )
                ])
            ],
            userID: "user-1"
        )

        #expect(canvases.map(\.id) == ["canvas-2", "shared"])
        #expect(canvases.last?.regionID == "region-b")
        #expect(canvases.map(\.updatedAtEpochMilliseconds) == [400, 300])
    }

    @Test func repositoryPreservesNestedStateWhenUpdatingExistingCanvas() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let existing = SavedCanvas(
            id: "canvas-existing",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "v1"),
            createdAtEpochMilliseconds: 10,
            updatedAtEpochMilliseconds: 20,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-existing",
                cloudVersion: 7,
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "pub-existing",
                publishedSlug: "original"
            )
        )
        _ = try repository.saveCanvas(existing)

        let updated = try repository.saveCanvas(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "canvas-existing",
            name: "Updated",
            notes: "v2",
            drawings: [],
            now: 99
        )

        #expect(updated.id == existing.id)
        #expect(updated.name == "Updated")
        #expect(updated.cloud == existing.cloud)
        #expect(updated.publish == existing.publish)
        let loaded = try #require(try repository.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "canvas-existing"))
        #expect(loaded.cloud == existing.cloud)
        #expect(loaded.publish == existing.publish)
        #expect(loaded.updatedAtEpochMilliseconds == 99)
    }

    @Test func repositoryFullModelSavePersistsNestedState() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let canvas = SavedCanvas(
            id: "canvas-full-save",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Full save", notes: "cloud"),
            createdAtEpochMilliseconds: 10,
            updatedAtEpochMilliseconds: 25,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-9",
                cloudVersion: 3,
                cloudSyncDirty: true,
                syncStatus: .conflict,
                syncErrorCode: .networkError,
                syncErrorMessage: "Offline"
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "pub-9",
                publishedSlug: "full-save",
                publishedVisibility: .unlisted
            )
        )

        _ = try repository.saveCanvas(canvas)

        let loaded = try #require(try repository.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "canvas-full-save"))
        #expect(loaded == canvas)
    }

    @Test func deleteAllCanvasesRemovesOnlyRequestedUserData() throws {
        let repository = CanvasRepository(
            rootDirectoryURL: URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
        )
        _ = try repository.saveCanvas(userID: "user-1", regionID: "region-1", canvasID: nil, name: "Mine", drawings: [])
        let otherUserCanvas = try repository.saveCanvas(userID: "user-2", regionID: "region-1", canvasID: nil, name: "Theirs", drawings: [])

        try repository.deleteAllCanvases(userID: "user-1")

        #expect(try repository.loadAllCanvases(userID: "user-1").isEmpty)
        #expect(try repository.loadAllCanvases(userID: "user-2") == [otherUserCanvas])
    }

    @Test func repositorySavesLoadsAndDeletesCanvases() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let drawing = MapDrawing(
            id: "line-1",
            featureType: .line,
            points: [GeoPoint(latitude: -35, longitude: 149), GeoPoint(latitude: -35.001, longitude: 149.001)]
        )

        let saved = try repository.saveCanvas(
            userID: "user-1",
            regionID: "region-1",
            canvasID: nil,
            name: "Field notes",
            notes: "ridge",
            drawings: [drawing],
            now: 123
        )
        let loaded = try repository.loadCanvases(userID: "user-1", regionID: "region-1")
        #expect(loaded == [saved])

        try repository.deleteCanvas(userID: "user-1", regionID: "region-1", canvasID: saved.id)
        #expect(try repository.loadCanvases(userID: "user-1", regionID: "region-1").isEmpty)
    }
}
