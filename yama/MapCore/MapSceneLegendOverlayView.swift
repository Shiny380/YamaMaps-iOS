import SwiftUI

struct VisibleLegendOverlayView: View {
    let visibleSourceLegends: [TileSource]

    var body: some View {
        let legend = selectFirstVisibleLegend(visibleSourceLegends)
        Group {
            switch legend {
            case let .colorScale(scale):
                ColorScaleLegendOverlayView(legend: scale)
            case let .colorWheel(wheel):
                ColorWheelLegendOverlayView(legend: wheel)
            case nil:
                EmptyView()
            }
        }
    }
}

private struct ColorScaleLegendOverlayView: View {
    let legend: ColorScaleLegend

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(legend.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 0) {
                ForEach(Array(legend.items.enumerated()), id: \.offset) { _, item in
                    ColorScaleLegendSwatchView(item: item)
                }
            }
            if let unit = legend.unit {
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ColorScaleLegendSwatchView: View {
    let item: LegendItem

    var body: some View {
        let backgroundColor = parseLegendColor(item.color) ?? Color.secondary.opacity(0.2)
        let foregroundColor = legendTextColor(backgroundColor)

        Text(item.label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(foregroundColor)
            .frame(width: 30, height: 30)
            .background(backgroundColor)
    }
}

private struct ColorWheelLegendOverlayView: View {
    let legend: ColorWheelLegend

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(legend.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ZStack {
                ForEach(Array(legend.items.enumerated()), id: \.offset) { index, item in
                    let count = max(legend.items.count, 1)
                    let angle = Angle.degrees((Double(index) / Double(count)) * 360 - 90)
                    let backgroundColor = parseLegendColor(item.color) ?? Color.secondary.opacity(0.2)
                    let foregroundColor = legendTextColor(backgroundColor)

                    Text(item.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(foregroundColor)
                        .frame(width: 22, height: 22)
                        .background(backgroundColor, in: Circle())
                        .offset(x: CGFloat(cos(angle.radians) * 24), y: CGFloat(sin(angle.radians) * 24))
                }

                Circle()
                    .strokeBorder(.secondary.opacity(0.6), lineWidth: 1)
                    .frame(width: 68, height: 68)
            }
            .frame(width: 80, height: 80)
            if let unit = legend.unit {
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct MapboxLogoOverlayView: View {
    var body: some View {
        Text("Mapbox")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.black.opacity(0.75), in: Capsule())
            .accessibilityLabel("Mapbox logo")
    }
}
