import SwiftUI

private let legendSwatchSize: CGFloat = 30
private let legendCornerRadius: CGFloat = 6
private let colorWheelSize: CGFloat = 96
private let colorWheelLabelRadiusFactor: CGFloat = 0.27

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
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(legend.items.enumerated()), id: \.offset) { _, item in
                ColorScaleLegendSwatchView(item: item)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: legendCornerRadius, style: .continuous))
    }
}

private struct ColorScaleLegendSwatchView: View {
    let item: LegendItem

    var body: some View {
        let backgroundColor = parseLegendColor(item.color) ?? legendFallbackColor
        let foregroundColor = legendTextColor(backgroundColor)

        ZStack {
            backgroundColor
            Text(item.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 2)
        }
        .frame(width: legendSwatchSize, height: legendSwatchSize)
    }
}

private struct ColorWheelLegendOverlayView: View {
    let legend: ColorWheelLegend

    var body: some View {
        let segments = buildColorWheelSegments(items: legend.items)

        ZStack {
            Canvas { context, size in
                let radius = min(size.width, size.height) / 2
                let center = CGPoint(x: size.width / 2, y: size.height / 2)

                for segment in segments {
                    var path = Path()
                    path.move(to: center)
                    path.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(segment.startAngle),
                        endAngle: .degrees(segment.startAngle + segment.sweepAngle),
                        clockwise: false
                    )
                    path.closeSubpath()
                    context.fill(path, with: .color(parseLegendColor(segment.item.color) ?? legendFallbackColor))
                }

                let inset = CGFloat(1)
                context.stroke(
                    Path(ellipseIn: CGRect(x: inset, y: inset, width: size.width - (inset * 2), height: size.height - (inset * 2))),
                    with: .color(.secondary.opacity(0.6)),
                    lineWidth: 2
                )
            }
            .frame(width: colorWheelSize, height: colorWheelSize)

            GeometryReader { proxy in
                let wheelSize = min(proxy.size.width, proxy.size.height)
                let labelRadius = wheelSize * colorWheelLabelRadiusFactor

                ZStack {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        let backgroundColor = parseLegendColor(segment.item.color) ?? legendFallbackColor
                        let foregroundColor = legendTextColor(backgroundColor)
                        let radians = segment.midAngle * .pi / 180

                        Text(segment.item.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(foregroundColor)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                            .offset(
                                x: cos(radians) * labelRadius,
                                y: sin(radians) * labelRadius
                            )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: colorWheelSize, height: colorWheelSize)
        }
        .frame(width: colorWheelSize, height: colorWheelSize)
    }
}

private var legendFallbackColor: Color {
    Color.secondary.opacity(0.2)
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
