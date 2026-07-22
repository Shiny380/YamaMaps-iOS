import SwiftUI
import Testing
@testable import yama

@MainActor
struct MapSceneVisibleSourcePolicyTests {
    @Test func visibleSourceLegendsFollowCurrentVisibleLayerGroups() {
        let tileSources = [
            "imagery": TileSource(
                id: "imagery",
                label: "Imagery",
                isRaster: true,
                layers: [StyleLayer(id: "imagery-layer")],
                legend: .colorScale(ColorScaleLegend(title: "Snow", unit: nil, items: [LegendItem(label: "L", color: "#FFFFFF")])),
                provider: nil
            ),
            "roads": TileSource(
                id: "roads",
                label: "Roads",
                layers: [StyleLayer(id: "roads-line")],
                legend: nil,
                provider: nil
            )
        ]
        let layerGroups = [
            "imagery": LayerGroup(id: "imagery", label: "Imagery", isRaster: true, layers: [StyleLayer(id: "imagery-layer")], visible: true),
            "roads": LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads-line")], visible: false)
        ]

        let visibleLegends = resolveVisibleSourceLegends(tileSources: tileSources, layerGroups: layerGroups)

        #expect(visibleLegends.map(\.id) == ["imagery"])
        #expect(selectFirstVisibleLegend(visibleLegends) != nil)
    }

    @Test func visibleSourceLegendsDeduplicateSourcesAcrossVisibleGroups() {
        let legend = SourceLegend.colorScale(
            ColorScaleLegend(title: "Slope", unit: nil, items: [LegendItem(label: "50", color: "#FF0000")])
        )
        let tileSources = [
            "slope": TileSource(
                id: "slope",
                label: "Slope",
                layers: [StyleLayer(id: "slope-a"), StyleLayer(id: "slope-b")],
                legend: legend,
                provider: nil
            )
        ]
        let layerGroups = [
            "a": LayerGroup(id: "a", label: "A", layers: [StyleLayer(id: "slope-a")], visible: true),
            "b": LayerGroup(id: "b", label: "B", layers: [StyleLayer(id: "slope-b")], visible: true)
        ]

        let visibleLegends = resolveVisibleSourceLegends(tileSources: tileSources, layerGroups: layerGroups)

        #expect(visibleLegends.count == 1)
        #expect(visibleLegends.first?.id == "slope")
    }

    @Test func visibleSourceLegendsSortByLabelBeforeSelection() {
        let aspectLegend = SourceLegend.colorWheel(
            ColorWheelLegend(
                title: "Aspect",
                unit: nil,
                items: [LegendItem(label: "N", color: "#00FF00"), LegendItem(label: "S", color: "#FF0000")]
            )
        )
        let slopeLegend = SourceLegend.colorScale(
            ColorScaleLegend(title: "Slope Angle", unit: nil, items: [LegendItem(label: "20-29", color: "#00FF00")])
        )
        let tileSources = [
            "z-slope": TileSource(id: "z-slope", label: "Slope", layers: [StyleLayer(id: "slope-layer")], legend: slopeLegend, provider: nil),
            "a-aspect": TileSource(id: "a-aspect", label: "Aspect", layers: [StyleLayer(id: "aspect-layer")], legend: aspectLegend, provider: nil)
        ]
        let layerGroups = [
            "slope": LayerGroup(id: "slope", label: "Slope", layers: [StyleLayer(id: "slope-layer")], visible: true),
            "aspect": LayerGroup(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect-layer")], visible: true)
        ]

        let visibleLegends = resolveVisibleSourceLegends(tileSources: tileSources, layerGroups: layerGroups)

        #expect(visibleLegends.map(\.label) == ["Aspect", "Slope"])
        #expect(selectFirstVisibleLegend(visibleLegends) == aspectLegend)
    }

    @Test func selectFirstVisibleLegendReturnsFirstLegendOnly() {
        let firstLegend = SourceLegend.colorScale(
            ColorScaleLegend(title: "First", unit: nil, items: [LegendItem(label: "20-29", color: "#00FF00")])
        )
        let secondLegend = SourceLegend.colorScale(
            ColorScaleLegend(title: "Second", unit: nil, items: [LegendItem(label: "North", color: "#0000FF")])
        )
        let visibleSourceLegends = [
            TileSource(id: "slope", label: "Slope", layers: [StyleLayer(id: "slope-layer")], legend: firstLegend, provider: nil),
            TileSource(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect-layer")], legend: secondLegend, provider: nil)
        ]

        let selectedLegend = selectFirstVisibleLegend(visibleSourceLegends)

        #expect(selectedLegend == firstLegend)
    }

    @Test func selectFirstVisibleLegendReturnsColorWheelWhenListedFirst() {
        let firstLegend = SourceLegend.colorWheel(
            ColorWheelLegend(
                title: "Aspect",
                unit: nil,
                items: [LegendItem(label: "N", color: "#00FF00"), LegendItem(label: "S", color: "#FF0000")]
            )
        )
        let secondLegend = SourceLegend.colorScale(
            ColorScaleLegend(title: "Slope", unit: nil, items: [LegendItem(label: "20-29", color: "#00FF00")])
        )
        let visibleSourceLegends = [
            TileSource(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect-layer")], legend: firstLegend, provider: nil),
            TileSource(id: "slope", label: "Slope", layers: [StyleLayer(id: "slope-layer")], legend: secondLegend, provider: nil)
        ]

        let selectedLegend = selectFirstVisibleLegend(visibleSourceLegends)

        #expect(selectedLegend == firstLegend)
    }

    @Test func mapboxLogoDependsOnVisibleMapboxProvider() {
        let tileSources = [
            "mapbox-source": TileSource(
                id: "mapbox-source",
                label: "Mapbox",
                layers: [StyleLayer(id: "mapbox-layer")],
                legend: nil,
                provider: "mapbox"
            )
        ]
        let hiddenGroups = [
            "mapbox-source": LayerGroup(id: "mapbox-source", label: "Mapbox", layers: [StyleLayer(id: "mapbox-layer")], visible: false)
        ]
        let visibleGroups = [
            "mapbox-source": LayerGroup(id: "mapbox-source", label: "Mapbox", layers: [StyleLayer(id: "mapbox-layer")], visible: true)
        ]

        #expect(shouldShowMapboxLogo(tileSources: tileSources, layerGroups: hiddenGroups) == false)
        #expect(shouldShowMapboxLogo(tileSources: tileSources, layerGroups: visibleGroups))
    }

    @Test func mapboxLogoProviderMatchIsCaseInsensitive() {
        let tileSources = [
            "mapbox-source": TileSource(
                id: "mapbox-source",
                label: "Mapbox",
                layers: [StyleLayer(id: "mapbox-layer")],
                legend: nil,
                provider: "MapBox"
            )
        ]
        let visibleGroups = [
            "mapbox-source": LayerGroup(id: "mapbox-source", label: "Mapbox", layers: [StyleLayer(id: "mapbox-layer")], visible: true)
        ]

        #expect(shouldShowMapboxLogo(tileSources: tileSources, layerGroups: visibleGroups))
    }

    @Test func parseLegendColorParsesRgbAndArgbHexValues() {
        #expect(parseLegendColor("#FFA500") != nil)
        #expect(parseLegendColor("80FFA500") != nil)
    }

    @Test func parseLegendColorReturnsNilForInvalidValues() {
        #expect(parseLegendColor("orange") == nil)
        #expect(parseLegendColor("#12") == nil)
    }

    @Test func legendTextColorReturnsConcreteContrastColor() {
        let lightText = legendTextColor(.white)
        let darkText = legendTextColor(.black)

        #expect(lightText == .black || lightText == .primary)
        #expect(darkText == .white || darkText == .primary)
    }
}
