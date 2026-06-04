import Testing
@testable import yama

@MainActor
struct MapStyleRuntimeParserTests {
    @Test func parsesSourceMetadataProviderLegendAndRasterDemRetention() throws {
        let styleJSON = #"""
        {
          "sources": {
            "imagery": {
              "type": "raster",
              "legend": {
                "type": "color-scale",
                "title": "Snow",
                "unit": "cm",
                "items": [
                  { "label": "Low", "color": "#111111" },
                  { "label": "High", "color": "#FFFFFF" }
                ]
              },
              "metadata": { "provider": "mapbox" }
            },
            "terrain-dem": {
              "type": "raster-dem"
            },
            "unused-vector": {
              "type": "vector"
            }
          },
          "layer-groups": {
            "imagery": {
              "label": "Imagery",
              "layers": ["imagery-layer"]
            }
          },
          "layers": [
            {
              "id": "imagery-layer",
              "source": "imagery"
            }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["imagery"] == TileSource(
            id: "imagery",
            label: "Imagery",
            type: "raster",
            isRaster: true,
            layers: [StyleLayer(id: "imagery-layer")],
            legend: .colorScale(ColorScaleLegend(
                title: "Snow",
                unit: "cm",
                items: [
                    LegendItem(label: "Low", color: "#111111"),
                    LegendItem(label: "High", color: "#FFFFFF")
                ]
            )),
            provider: "mapbox"
        ))
        #expect(runtime.tileSources["terrain-dem"] == TileSource(
            id: "terrain-dem",
            label: "Terrain Dem",
            type: "raster-dem",
            isRaster: false,
            layers: [],
            legend: nil,
            provider: nil
        ))
        #expect(runtime.tileSources["unused-vector"] == nil)
    }

    @Test func rasterSourceWithMultipleLayersThrows() {
        let styleJSON = #"""
        {
          "sources": {
            "imagery": { "type": "raster" }
          },
          "layer-groups": {
            "imagery": {
              "label": "Imagery",
              "layers": ["imagery-a", "imagery-b"]
            }
          },
          "layers": [
            { "id": "imagery-a", "source": "imagery" },
            { "id": "imagery-b", "source": "imagery" }
          ]
        }
        """#

        #expect(throws: StyleRuntimeParserError.rasterSourceHasMultipleLayers(sourceID: "imagery")) {
            _ = try parseStyleRuntime(styleJSON: styleJSON)
        }
    }

    @Test func parsesStringEncodedColorWheelLegend() throws {
        let styleJSON = #"""
        {
          "sources": {
            "wind": {
              "type": "vector",
              "legend": "{\"type\":\"color-wheel\",\"title\":\"Aspect\",\"items\":[{\"label\":\"N\",\"color\":\"#000000\"},{\"label\":\"S\",\"color\":\"#FFFFFF\"}]}"
            }
          },
          "layer-groups": {
            "wind": {
              "label": "Wind",
              "layers": ["wind-layer"]
            }
          },
          "layers": [
            { "id": "wind-layer", "source": "wind" }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["wind"]?.legend == .colorWheel(ColorWheelLegend(
            title: "Aspect",
            unit: nil,
            items: [
                LegendItem(label: "N", color: "#000000"),
                LegendItem(label: "S", color: "#FFFFFF")
            ]
        )))
    }
}
