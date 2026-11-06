import Testing
@testable import yama

@MainActor
struct MapStyleLoadCallbackTests {
    @Test func loadedStyleIDResolutionUsesLoadedURIForOnlineMode() {
        #expect(
            resolveLoadedStyleID(
                loadedStyleURI: "https://example.com/v1/tiles/styles/satellite/style.json",
                activeMode: .online,
                selectedStyleID: "terrain"
            ) == "satellite"
        )
    }

    @Test func loadedStyleIDResolutionPrefersSelectedStyleForOfflineMode() {
        #expect(
            resolveLoadedStyleID(
                loadedStyleURI: "https://example.com/v1/tiles/styles/satellite/style.json",
                activeMode: .offline,
                selectedStyleID: "terrain"
            ) == "terrain"
        )
        #expect(
            resolveLoadedStyleID(
                loadedStyleURI: "https://example.com/v1/tiles/styles/satellite/style.json",
                activeMode: .offline,
                selectedStyleID: nil
            ) == "satellite"
        )
    }

    @Test func invalidOnlineStylesNeverMarkTheStyleAsLoaded() {
        let uri = "https://example.com/v1/tiles/styles/terrain/style.json"
        let bucket = StyleStateBucket(selectedStyleID: "terrain", requestedStyleURI: uri)
        for json in [nil, "", "{bad-json}", "{\"sources\":{},\"layers\":[]}", "{\"sources\":{},\"layers\":[],\"layer-groups\":{}}"] as [String?] {
            #expect(!isUsableOnlineStyleJSON(json))
            #expect(applyStyleLoadedCallback(
                currentBucket: bucket,
                loadedStyleURI: uri,
                loadedStyleJSON: json,
                resolvedStyleID: "terrain",
                activeMode: .online
            ) == nil)
        }
    }


    @Test func validOnlineStyleKeepsLayerGroupsAndOverrides() {
        let uri = "https://example.com/v1/tiles/styles/terrain/style.json"
        let bucket = StyleStateBucket(selectedStyleID: "terrain", requestedStyleURI: uri)
        let json = #"""
        {
          "sources": {"base": {"type": "vector"}},
          "layers": [{"id": "base-fill", "source": "base"}],
          "layer-groups": {
            "base": {"label": "Base", "layers": ["base-fill"]}
          }
        }
        """#
        #expect(isUsableOnlineStyleJSON(json))
        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: uri,
            loadedStyleJSON: json,
            resolvedStyleID: "terrain",
            activeMode: .online
        )
        #expect(updated?.loadedStyleURI == uri)
        #expect(updated?.layerGroups["base"] != nil)
    }

    @Test func offlineStylesRetainPermissiveMetadataHandling() {
        let bucket = StyleStateBucket(selectedStyleID: "terrain", requestedStyleURI: "file:///style.json")
        #expect(applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "file:///style.json",
            loadedStyleJSON: nil,
            resolvedStyleID: "terrain",
            activeMode: .offline
        )?.loadedStyleURI == "file:///style.json")
    }

    @Test func staleLoadedStyleCallbackIsIgnoredWhenURIsDoNotMatch() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/satellite.json",
            loadedStyleJSON: "{\"version\":8}",
            resolvedStyleID: "satellite"
        )

        #expect(updated == nil)
    }

    @Test func missingLoadedStyleURIIsIgnoredAsStale() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: nil,
            loadedStyleJSON: "{\"version\":8}",
            resolvedStyleID: "terrain"
        )

        #expect(updated == nil)
    }

    @Test func matchingLoadedStyleCallbackUpdatesLoadedFieldsAndMergesOverrides() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#
        let overrides: [String: LayerGroupOverride] = [
            "imagery": LayerGroupOverride(visible: false, opacity: 0.25)
        ]

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain",
            layerOverrides: overrides
        )

        #expect(updated?.selectedStyleID == "terrain")
        #expect(updated?.requestedStyleURI == "https://example.com/terrain.json")
        #expect(updated?.loadedStyleURI == "https://example.com/terrain.json")
        #expect(updated?.tileSettings == [
            "raster-source": TileSource(
                id: "raster-source",
                label: "Raster Source",
                type: "raster",
                isRaster: true,
                layers: [StyleLayer(id: "imagery-layer")],
                legend: nil,
                provider: nil
            )
        ])
        #expect(updated?.layerGroups["imagery"]?.visible == false)
        #expect(updated?.layerGroups["imagery"]?.opacity == 0.25)
        #expect(updated?.layerGroups["imagery"]?.isRaster == true)
    }

    @Test func matchingCallbackPropagatesCustomSourceLabelIntoStyleState() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "mapbox-satellite": { "type": "raster" }
          },
          "source-labels": {
            "mapbox-satellite": "Satellite"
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
              "source": "mapbox-satellite"
            }
          ]
        }
        """#

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain"
        )

        #expect(updated?.tileSettings["mapbox-satellite"]?.label == "Satellite")
    }

    @Test func matchingCallbackUsesParsedDefaultsWhenOverridesAreNil() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain",
            layerOverrides: nil
        )

        // Defaults from style JSON: visible=true, opacity=0.6
        #expect(updated?.layerGroups["imagery"]?.visible == true)
        #expect(updated?.layerGroups["imagery"]?.opacity == 0.6)
    }

    @Test func matchingCallbackMergesOverrideVisibleOnlyWithoutChangingOpacity() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#
        let overrides: [String: LayerGroupOverride] = [
            "imagery": LayerGroupOverride(visible: false, opacity: nil)
        ]

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain",
            layerOverrides: overrides
        )

        #expect(updated?.layerGroups["imagery"]?.visible == false)
        // Opacity should stay at the parsed default (0.6) since override didn't set it
        #expect(updated?.layerGroups["imagery"]?.opacity == 0.6)
    }

    @Test func matchingCallbackPreservesGroupFieldsNotInOverride() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#
        let overrides: [String: LayerGroupOverride] = [
            "imagery": LayerGroupOverride(visible: nil, opacity: 0.8)
        ]

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain",
            layerOverrides: overrides
        )

        // Visible stays as parsed (true), only opacity changed
        #expect(updated?.layerGroups["imagery"]?.visible == true)
        #expect(updated?.layerGroups["imagery"]?.opacity == 0.8)
        #expect(updated?.layerGroups["imagery"]?.label == "Imagery")
        #expect(updated?.layerGroups["imagery"]?.isRaster == true)
    }

    @Test func matchingCallbackIgnoresOverrideForNonexistentGroupID() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#
        let overrides: [String: LayerGroupOverride] = [
            "nonexistent": LayerGroupOverride(visible: false, opacity: 0.1)
        ]

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain",
            layerOverrides: overrides
        )

        // Imagery group should not be affected by the override for a different group
        #expect(updated?.layerGroups["imagery"]?.visible == true)
        #expect(updated?.layerGroups["imagery"]?.opacity == 0.6)
    }

    @Test func defaultStyleCallbackSkipsCustomRuntimeParsing() {
        let bucket = StyleStateBucket(
            selectedStyleID: nil,
            requestedStyleURI: defaultMapStyleURI
        )
        let styleJSON = #"""
        {
          "sources": {
            "raster-source": { "type": "raster" }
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
              "source": "raster-source"
            }
          ]
        }
        """#

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: defaultMapStyleURI,
            loadedStyleJSON: styleJSON,
            resolvedStyleID: nil
        )

        #expect(updated?.loadedStyleURI == defaultMapStyleURI)
        #expect(updated?.tileSettings.isEmpty == true)
        #expect(updated?.layerGroups.isEmpty == true)
    }

    @Test func staleCallbackStillReturnsNilEvenWhenOverridesAreProvided() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let overrides: [String: LayerGroupOverride] = [
            "imagery": LayerGroupOverride(visible: false, opacity: 0.25)
        ]

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/satellite.json",
            loadedStyleJSON: "{\"version\":8}",
            resolvedStyleID: "satellite",
            layerOverrides: overrides
        )

        #expect(updated == nil)
    }

    @Test func matchingCallbackPreservesLockedGroupMetadataWithoutConcreteLayers() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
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
            "satellite": {
              "label": "Satellite",
              "access": "pro",
              "layers": ["satellite-fill"]
            }
          },
          "layers": [
            {
              "id": "free-fill",
              "source": "base"
            }
          ]
        }
        """#

        let updated = applyStyleLoadedCallback(
            currentBucket: bucket,
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: styleJSON,
            resolvedStyleID: "terrain"
        )

        #expect(updated?.layerGroups["satellite"] == LayerGroup(
            id: "satellite",
            label: "Satellite",
            access: .pro,
            layers: [],
            visible: false,
            opacity: 0.6
        ))
    }
}
