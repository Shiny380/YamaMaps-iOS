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
