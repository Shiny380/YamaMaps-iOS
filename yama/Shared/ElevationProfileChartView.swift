import SwiftUI
import Charts
import UIKit

struct ElevationProfileChartView: View {
    let profile: ElevationProfile
    let color: Color
    var height: CGFloat = 144
    var onSelectionChanged: ((ElevationProfileSample?) -> Void)? = nil

    @State private var selectedDistanceMeters: Double?
    @State private var selectedSampleIndex: Int?
    @State private var feedbackGenerator = UISelectionFeedbackGenerator()

    var body: some View {
        Chart {
            ForEach(profile.samples, id: \.distanceMeters) { sample in
                AreaMark(
                    x: .value("Distance", sample.distanceMeters),
                    yStart: .value("Baseline", chartYDomain.lowerBound),
                    yEnd: .value("Elevation", sample.elevationMeters)
                )
                .foregroundStyle(
                    .linearGradient(
                        colors: [color.opacity(0.3), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Distance", sample.distanceMeters),
                    y: .value("Elevation", sample.elevationMeters)
                )
                .interpolationMethod(.linear)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(color)
            }

            if let selectedSample {
                RuleMark(x: .value("Selected distance", selectedSample.distanceMeters))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        selectionLabel(for: selectedSample)
                    }

                PointMark(
                    x: .value("Selected distance", selectedSample.distanceMeters),
                    y: .value("Selected elevation", selectedSample.elevationMeters)
                )
                .foregroundStyle(color)
                .symbolSize(80)
            }
        }
        .chartYScale(domain: chartYDomain)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: [chartYDomain.lowerBound, chartYDomain.upperBound]) { value in
                AxisGridLine().foregroundStyle(.clear)
                AxisTick().foregroundStyle(.clear)
                AxisValueLabel {
                    if let elevationMeters = value.as(Double.self) {
                        Text(formatDrawingElevationAxisValue(elevationMeters))
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDistanceMeters)
        .transaction { transaction in
            transaction.animation = nil
        }
        .frame(height: height)
        .accessibilityLabel("Elevation profile")
        .accessibilityValue(accessibilityValue)
        .onChange(of: selectedDistanceMeters) { _, newValue in
            updateSelection(for: newValue)
        }
        .onChange(of: profile.samples) { _, _ in
            clearSelection()
        }
        .onAppear {
            feedbackGenerator.prepare()
        }
    }

    private var chartYDomain: ClosedRange<Double> {
        drawingElevationChartDomain(for: profile.samples)
    }

    private var accessibilityValue: String {
        guard let selectedSample else {
            return "No selected elevation"
        }
        return "\(formatDrawingElevationAxisValue(selectedSample.elevationMeters)) meters selected"
    }

    private var selectedSample: ElevationProfileSample? {
        guard let selectedSampleIndex, profile.samples.indices.contains(selectedSampleIndex) else {
            return nil
        }
        return profile.samples[selectedSampleIndex]
    }

    private func selectionLabel(for sample: ElevationProfileSample) -> some View {
        Text("\(formatDrawingElevationAxisValue(sample.elevationMeters)) m")
            .font(.caption.monospacedDigit())
            .foregroundStyle(MapChromeStyle.foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(MapChromeStyle.background, in: RoundedRectangle(cornerRadius: 6))
    }

    private func clearSelection() {
        selectedDistanceMeters = nil
        guard selectedSampleIndex != nil else {
            return
        }
        selectedSampleIndex = nil
        onSelectionChanged?(nil)
    }

    private func updateSelection(for distanceMeters: Double?) {
        guard let distanceMeters else {
            clearSelection()
            return
        }

        let nearestSampleIndex = nearestElevationProfileSampleIndex(
            toDistanceMeters: distanceMeters,
            in: profile.samples
        )
        guard nearestSampleIndex != selectedSampleIndex else {
            return
        }
        let shouldTriggerHaptic = selectedSampleIndex == nil
        selectedSampleIndex = nearestSampleIndex
        onSelectionChanged?(selectedSample)
        if shouldTriggerHaptic {
            feedbackGenerator.selectionChanged()
            feedbackGenerator.prepare()
        }
    }
}

func drawingElevationChartDomain(for samples: [ElevationProfileSample]) -> ClosedRange<Double> {
    let elevations = samples.map(\.elevationMeters)
    guard let minimum = elevations.min(), let maximum = elevations.max() else {
        return 0...1
    }
    if minimum == maximum {
        return (minimum - 1)...(maximum + 1)
    }
    return minimum...maximum
}

func formatDrawingElevationAxisValue(_ elevationMeters: Double) -> String {
    let roundedToTenth = (elevationMeters * 10).rounded() / 10
    let roundedToWholeMeter = roundedToTenth.rounded()
    if roundedToTenth == roundedToWholeMeter {
        return String(format: "%.0f", locale: Locale(identifier: "en_US_POSIX"), roundedToWholeMeter)
    }
    return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), roundedToTenth)
}

func nearestElevationProfileSample(
    toDistanceMeters distanceMeters: Double,
    in samples: [ElevationProfileSample],
) -> ElevationProfileSample? {
    guard let index = nearestElevationProfileSampleIndex(
        toDistanceMeters: distanceMeters,
        in: samples
    ) else {
        return nil
    }
    return samples[index]
}

func nearestElevationProfileSampleIndex(
    toDistanceMeters distanceMeters: Double,
    in samples: [ElevationProfileSample],
) -> Int? {
    guard let first = samples.first else {
        return nil
    }
    guard let last = samples.last else {
        return 0
    }
    if distanceMeters <= first.distanceMeters {
        return 0
    }
    if distanceMeters >= last.distanceMeters {
        return samples.count - 1
    }

    var lowerBound = 0
    var upperBound = samples.count - 1

    while lowerBound < upperBound {
        let middleIndex = lowerBound + (upperBound - lowerBound) / 2
        if samples[middleIndex].distanceMeters < distanceMeters {
            lowerBound = middleIndex + 1
        } else {
            upperBound = middleIndex
        }
    }

    let upperIndex = lowerBound
    let upperSample = samples[upperIndex]
    if upperSample.distanceMeters == distanceMeters {
        return upperIndex
    }

    let lowerIndex = upperIndex - 1
    let lowerSample = samples[lowerIndex]
    let lowerDistance = distanceMeters - lowerSample.distanceMeters
    let upperDistance = upperSample.distanceMeters - distanceMeters
    return lowerDistance <= upperDistance ? lowerIndex : upperIndex
}
