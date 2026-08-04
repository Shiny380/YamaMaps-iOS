import Testing
@testable import yama

@MainActor
struct MapStyleLayerGroupsParserTests {
    @Test func parsesCustomLayerGroupsContractAndResolvesConcreteLayers() {
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" },
            "vector-source": { "type": "vector" }
          },
          "layer-groups": {
            "imagery": {
              "label": "Imagery",
              "layers": ["imagery-layer"],
              "avoid_overlap": true
            },
            "trails": {
              "label": "Trails",
              "layers": ["trail-line"]
            },
            "empty": {
              "label": "Empty",
              "layers": ["missing-layer"]
            }
          },
          "layers": [
            {
              "id": "imagery-layer",
              "source": "raster-source",
              "layout": { "visibility": "none" },
              "paint": { "raster-opacity": 0.25 }
            },
            {
              "id": "trail-line",
              "source": "vector-source"
            }
          ]
        }
        """#

        let groups = parseStyleLayerGroups(styleJSON: styleJSON)

        #expect(groups["imagery"] == LayerGroup(
            id: "imagery",
            label: "Imagery",
            isRaster: true,
            layers: [StyleLayer(id: "imagery-layer")],
            visible: false,
            opacity: 0.25,
            avoidOverlap: true
        ))
        #expect(groups["trails"] == LayerGroup(
            id: "trails",
            label: "Trails",
            isRaster: false,
            layers: [StyleLayer(id: "trail-line")],
            visible: true,
            opacity: 0.6,
            avoidOverlap: false
        ))
        #expect(groups["empty"] == nil)
    }

    @Test func parseStyleRuntimeOrdersLayerGroupsByDisplayOrder() throws {
        let styleJSON = #"""
        {
          "sources": {
            "aspect-source": { "type": "vector" },
            "slope-source": { "type": "vector" },
            "roads-source": { "type": "vector" }
          },
          "layer-groups": {
            "slope-angle": {
              "label": "Slope Angle",
              "display_order": 1,
              "layers": ["slope-layer"],
              "avoid_overlap": true
            },
            "aspect": {
              "label": "Aspect",
              "display_order": 2,
              "layers": ["aspect-layer"]
            },
            "roads": {
              "label": "Roads",
              "display_order": 3,
              "layers": ["roads-layer"]
            }
          },
          "layers": [
            {
              "id": "aspect-layer",
              "source": "aspect-source"
            },
            {
              "id": "roads-layer",
              "source": "roads-source"
            },
            {
              "id": "slope-layer",
              "source": "slope-source"
            }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.layerGroupOrder == ["slope-angle", "aspect", "roads"])
    }

    @Test func parsesOpacityFromStopsExpressionUsingLastStopValue() {
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
          },
          "layer-groups": {
            "snow": {
              "label": "Snow",
              "layers": ["snow-layer"]
            }
          },
          "layers": [
            {
              "id": "snow-layer",
              "source": "raster-source",
              "paint": {
                "raster-opacity": {
                  "stops": [[1, 0.1], [10, 0.8]]
                }
              }
            }
          ]
        }
        """#

        let groups = parseStyleLayerGroups(styleJSON: styleJSON)

        #expect(groups["snow"]?.opacity == 0.8)
    }

    @Test func invalidOrMissingLayerGroupContractReturnsEmptyResult() {
        #expect(parseStyleLayerGroups(styleJSON: "{}") == [:])
        #expect(parseStyleLayerGroups(styleJSON: #"{"layer-groups":[]}"#) == [:])
    }
}
