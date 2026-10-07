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

    @Test func parsesOptionalCustomSourceLabelsWithFormatterFallback() throws {
        let styleJSON = #"""
        {
          "sources": {
            "terrain-rgb": {
              "type": "raster-dem"
            },
            "mapbox-satellite": {
              "type": "raster"
            },
            "base_map": {
              "type": "vector"
            }
          },
          "source-labels": {
            "terrain-rgb": "Terrain",
            "mapbox-satellite": "Satellite"
          },
          "layer-groups": {
            "satellite": {
              "label": "Satellite",
              "layers": ["satellite-layer"]
            },
            "base": {
              "label": "Base",
              "layers": ["base-layer"]
            }
          },
          "layers": [
            {
              "id": "satellite-layer",
              "source": "mapbox-satellite"
            },
            {
              "id": "base-layer",
              "source": "base_map"
            }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["terrain-rgb"]?.label == "Terrain")
        #expect(runtime.tileSources["mapbox-satellite"]?.label == "Satellite")
        #expect(runtime.tileSources["base_map"]?.label == "Base Map")
    }

    @Test func sourceLabelsObjectIsOptionalAndInvalidValuesFallBack() throws {
        let styleWithoutLabels = #"""
        {
          "sources": {
            "terrain-rgb": {
              "type": "raster-dem"
            }
          },
          "layers": []
        }
        """#
        let styleWithInvalidLabels = #"""
        {
          "sources": {
            "terrain-rgb": {
              "type": "raster-dem"
            },
            "mapbox-satellite": {
              "type": "raster-dem"
            }
          },
          "source-labels": {
            "terrain-rgb": "   ",
            "mapbox-satellite": 123
          },
          "layers": []
        }
        """#

        let noLabelsRuntime = try parseStyleRuntime(styleJSON: styleWithoutLabels)
        #expect(noLabelsRuntime.tileSources["terrain-rgb"]?.label == "Terrain Rgb")
        let invalidRuntime = try parseStyleRuntime(styleJSON: styleWithInvalidLabels)
        #expect(invalidRuntime.tileSources["terrain-rgb"]?.label == "Terrain Rgb")
        #expect(invalidRuntime.tileSources["mapbox-satellite"]?.label == "Mapbox Satellite")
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

    @Test func parsesStringEncodedColorScaleLegend() throws {
        let styleJSON = #"""
        {
          "sources": {
            "slope": {
              "type": "vector",
              "legend": "{\"type\":\"color-scale\",\"title\":\"Slope Angle\",\"unit\":\"degrees\",\"items\":[{\"label\":\"20-29\",\"color\":\"#00FF00\"}]}"
            }
          },
          "layer-groups": {
            "slope": {
              "label": "Slope",
              "layers": ["slope-layer"]
            }
          },
          "layers": [
            { "id": "slope-layer", "source": "slope" }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["slope"]?.legend == .colorScale(ColorScaleLegend(
            title: "Slope Angle",
            unit: "degrees",
            items: [
                LegendItem(label: "20-29", color: "#00FF00")
            ]
        )))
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

    @Test func acceptsColourScaleAlias() throws {
        let styleJSON = #"""
        {
          "sources": {
            "slope": {
              "type": "vector",
              "legend": {
                "type": "colour-scale",
                "title": "Slope Angle",
                "items": [
                  { "label": "30-39", "color": "#FFFF00" }
                ]
              }
            }
          },
          "layer-groups": {
            "slope": {
              "label": "Slope",
              "layers": ["slope-layer"]
            }
          },
          "layers": [
            { "id": "slope-layer", "source": "slope" }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["slope"]?.legend == .colorScale(ColorScaleLegend(
            title: "Slope Angle",
            unit: nil,
            items: [LegendItem(label: "30-39", color: "#FFFF00")]
        )))
    }

    @Test func returnsNilForMalformedLegendJsonString() throws {
        let styleJSON = #"""
        {
          "sources": {
            "broken": {
              "type": "vector",
              "legend": "{bad json"
            }
          },
          "layer-groups": {
            "broken": {
              "label": "Broken",
              "layers": ["broken-layer"]
            }
          },
          "layers": [
            { "id": "broken-layer", "source": "broken" }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["broken"]?.legend == nil)
    }

    @Test func returnsNilForUnsupportedLegendType() throws {
        let styleJSON = legendRuntimeStyleJSON(legendJSON: #"""
        {
          "type": "gradient",
          "title": "Slope Angle",
          "items": [
            { "label": "20-29", "color": "#00FF00" }
          ]
        }
        """#)

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["legend-source"]?.legend == nil)
    }

    @Test func returnsNilForColorWheelWithTooFewItems() throws {
        let styleJSON = legendRuntimeStyleJSON(legendJSON: #"""
        {
          "type": "color-wheel",
          "title": "Aspect",
          "items": [
            { "label": "N", "color": "#00FF00" }
          ]
        }
        """#)

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["legend-source"]?.legend == nil)
    }

    @Test func returnsNilForColorWheelWithTooManyItems() throws {
        let styleJSON = legendRuntimeStyleJSON(legendJSON: #"""
        {
          "type": "color-wheel",
          "title": "Aspect",
          "items": [
            { "label": "1", "color": "#111111" },
            { "label": "2", "color": "#222222" },
            { "label": "3", "color": "#333333" },
            { "label": "4", "color": "#444444" },
            { "label": "5", "color": "#555555" },
            { "label": "6", "color": "#666666" },
            { "label": "7", "color": "#777777" },
            { "label": "8", "color": "#888888" },
            { "label": "9", "color": "#999999" }
          ]
        }
        """#)

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["legend-source"]?.legend == nil)
    }

    @Test func returnsNilForColorWheelWithoutTitle() throws {
        let styleJSON = legendRuntimeStyleJSON(legendJSON: #"""
        {
          "type": "color-wheel",
          "items": [
            { "label": "N", "color": "#00FF00" },
            { "label": "S", "color": "#FF0000" }
          ]
        }
        """#)

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["legend-source"]?.legend == nil)
    }

    @Test func returnsNilForColorWheelWithInvalidItem() throws {
        let styleJSON = legendRuntimeStyleJSON(legendJSON: #"""
        {
          "type": "color-wheel",
          "title": "Aspect",
          "items": [
            { "label": "N", "color": "#00FF00" },
            { "label": "", "color": "#FF0000" }
          ]
        }
        """#)

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.tileSources["legend-source"]?.legend == nil)
    }

    @Test func ordersLayerGroupsByDisplayOrderWithDeterministicFallbacks() throws {
        let styleJSON = #"""
        {
          "sources": {},
          "layer-groups": {
            "alpha": {
              "label": "Alpha",
              "display_order": true,
              "layers": []
            },
            "zeta": {
              "label": "Zeta",
              "layers": []
            },
            "aspect": {
              "label": "Aspect",
              "display_order": 2,
              "layers": []
            },
            "skiing": {
              "label": "Skiing",
              "display_order": 1,
              "layers": []
            },
            "hiking": {
              "label": "Hiking",
              "display_order": 1,
              "layers": []
            }
          },
          "layers": []
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.layerGroupOrder == ["hiking", "skiing", "aspect", "alpha", "zeta"])
    }

    @Test func preservesLockedLayerGroupMetadataWhenConcreteLayersAreFilteredOut() throws {
        let styleJSON = #"""
        {
          "sources": {
            "base": { "type": "vector" }
          },
          "layer-groups": {
            "free": {
              "label": "Free",
              "layers": ["free-fill"]
            },
            "pro": {
              "label": "Pro",
              "access": "pro",
              "layers": ["pro-fill", "pro-ref"]
            }
          },
          "layers": [
            { "id": "free-fill", "source": "base" }
          ]
        }
        """#

        let runtime = try parseStyleRuntime(styleJSON: styleJSON)

        #expect(runtime.layerGroupOrder == ["free", "pro"])
        #expect(runtime.layerGroups["free"] == LayerGroup(
            id: "free",
            label: "Free",
            layers: [StyleLayer(id: "free-fill")],
            visible: true,
            opacity: 0.6
        ))
        #expect(runtime.layerGroups["pro"] == LayerGroup(
            id: "pro",
            label: "Pro",
            access: .pro,
            layers: [],
            visible: false,
            opacity: 0.6
        ))
    }
}

private func legendRuntimeStyleJSON(legendJSON: String) -> String {
    #"""
    {
      "sources": {
        "legend-source": {
          "type": "vector",
          "legend": 
    """# + legendJSON + #"""
        }
      },
      "layer-groups": {
        "legend-group": {
          "label": "Legend",
          "layers": ["legend-layer"]
        }
      },
      "layers": [
        { "id": "legend-layer", "source": "legend-source" }
      ]
    }
    """#
}
