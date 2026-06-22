import Foundation
import Testing
@testable import yama

struct DrawingLineTrackingTests {
    private let toleranceMeters = 0.5
    private let origin = GeoPoint(latitude: 0, longitude: 0)

    @Test func calculateLineTrackingResultFindsClosestPointInMiddleOfSegment() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 100))
        let location = offsetPoint(origin, eastMeters: 50, northMeters: 30)

        let result = calculateLineTrackingResult(drawing: drawing, location: location)

        #expect(abs((result?.distanceToStartMeters ?? 0) - 80) < toleranceMeters)
        #expect(abs((result?.distanceToEndMeters ?? 0) - 80) < toleranceMeters)
        #expect(abs(segmentDistanceMeters(origin, result?.closestPoint ?? origin) - 50) < toleranceMeters)
    }

    @Test func calculateLineTrackingResultSnapsToStartVertex() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 100))
        let location = offsetPoint(origin, eastMeters: -20)

        let result = calculateLineTrackingResult(drawing: drawing, location: location)

        #expect(abs((result?.distanceToStartMeters ?? 0) - 20) < toleranceMeters)
        #expect(abs((result?.distanceToEndMeters ?? 0) - 120) < toleranceMeters)
        #expect(abs(segmentDistanceMeters(origin, result?.closestPoint ?? origin) - 0) < toleranceMeters)
    }

    @Test func calculateLineTrackingResultSnapsToEndVertex() {
        let end = offsetPoint(origin, eastMeters: 100)
        let drawing = lineDrawing(origin, end)
        let location = offsetPoint(origin, eastMeters: 125)

        let result = calculateLineTrackingResult(drawing: drawing, location: location)

        #expect(abs((result?.distanceToStartMeters ?? 0) - 125) < toleranceMeters)
        #expect(abs((result?.distanceToEndMeters ?? 0) - 25) < toleranceMeters)
        #expect(abs(segmentDistanceMeters(end, result?.closestPoint ?? end) - 0) < toleranceMeters)
    }

    @Test func calculateLineTrackingResultUsesCumulativeDistanceAcrossSegments() {
        let elbow = offsetPoint(origin, eastMeters: 100)
        let end = offsetPoint(elbow, northMeters: 100)
        let drawing = lineDrawing(origin, elbow, end)
        let location = offsetPoint(origin, eastMeters: 130, northMeters: 40)

        let result = calculateLineTrackingResult(drawing: drawing, location: location)

        #expect(abs((result?.distanceToStartMeters ?? 0) - 170) < toleranceMeters)
        #expect(abs((result?.distanceToEndMeters ?? 0) - 90) < toleranceMeters)
        #expect(abs(segmentDistanceMeters(location, result?.closestPoint ?? origin) - 30) < toleranceMeters)
    }

    @Test func calculateLineTrackingResultReturnsNilForInvalidLine() {
        let drawing = MapDrawing(id: "1", featureType: .line, points: [origin])
        #expect(calculateLineTrackingResult(drawing: drawing, location: origin) == nil)
    }

    @Test func resolveTrackedLineDrawingReturnsNullWhenCanvasChangedOrLineInvalid() {
        let trackedID = "11"
        let validLine = lineDrawing(id: trackedID)
        let invalidReplacement = MapDrawing(id: trackedID, featureType: .line, points: [origin])
        let trackedTarget = TrackedLineTarget.drawing(trackedID)

        #expect(resolveTrackedLineDrawing(drawings: [validLine], trackedLineTarget: trackedTarget) == validLine)
        #expect(resolveTrackedLineDrawing(drawings: [], trackedLineTarget: trackedTarget) == nil)
        #expect(resolveTrackedLineDrawing(drawings: [invalidReplacement], trackedLineTarget: trackedTarget) == nil)
        #expect(resolveTrackedLineDrawing(drawings: [lineDrawing(id: "99")], trackedLineTarget: trackedTarget) == nil)
    }

    @Test func resolveTrackedLineDrawingReturnsSyntheticSavedRouteLine() throws {
        let trackedTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-11",
            routeRegionID: "region-1",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))

        let resolved = resolveTrackedLineDrawing(
            drawings: [],
            trackedLineTarget: trackedTarget,
            activeRecordingRegionID: "region-1",
            availableSavedRouteRecordingIDs: ["route-11"]
        )

        #expect(resolved?.points == [origin, GeoPoint(latitude: 0, longitude: 1)])
    }

    @Test func resolveTrackedLineDrawingClearsSavedRouteWhenRegionChanges() throws {
        let trackedTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-11",
            routeRegionID: "region-1",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))

        let resolved = resolveTrackedLineDrawing(
            drawings: [],
            trackedLineTarget: trackedTarget,
            activeRecordingRegionID: "region-2",
            availableSavedRouteRecordingIDs: ["route-11"]
        )

        #expect(resolved == nil)
    }

    @Test func resolveTrackedLineDrawingClearsSavedRouteWhenRecordingMissing() throws {
        let trackedTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-11",
            routeRegionID: "region-1",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))

        let resolved = resolveTrackedLineDrawing(
            drawings: [],
            trackedLineTarget: trackedTarget,
            activeRecordingRegionID: "region-1",
            availableSavedRouteRecordingIDs: ["route-99"]
        )

        #expect(resolved == nil)
    }

    @Test func resolveLineTrackingEffectUpdateMatchesAndroidRules() {
        #expect(resolveLineTrackingEffectUpdate(trackedLineTarget: .drawing("5"), trackedLineDrawing: nil, hasUserLocationFix: true) == .clearTracking)
        #expect(resolveLineTrackingEffectUpdate(trackedLineTarget: .drawing("5"), trackedLineDrawing: lineDrawing(id: "5"), hasUserLocationFix: false) == .clearDistances)
        #expect(resolveLineTrackingEffectUpdate(trackedLineTarget: .drawing("5"), trackedLineDrawing: lineDrawing(id: "5"), hasUserLocationFix: true) == .recalculate)
        #expect(resolveLineTrackingEffectUpdate(trackedLineTarget: nil, trackedLineDrawing: nil, hasUserLocationFix: true) == .clearDistances)
    }

    @Test func resolveLineTrackingEffectResolutionClearsTrackingWhenTrackedDrawingDisappears() {
        let resolution = resolveLineTrackingEffectResolution(
            trackedLineTarget: .drawing("5"),
            trackedLineDrawing: nil,
            currentLocation: currentLocation(latitude: 0, longitude: 0, sourceDescription: "gps")
        )

        #expect(resolution.trackedLineTarget == nil)
        #expect(resolution.trackedLineDistances == nil)
    }

    @Test func resolveLineTrackingEffectResolutionClearsOnlyDistancesWhenLocationProviderUnavailable() {
        let trackedTarget = TrackedLineTarget.drawing("5")
        let resolution = resolveLineTrackingEffectResolution(
            trackedLineTarget: trackedTarget,
            trackedLineDrawing: lineDrawing(id: "5"),
            currentLocation: currentLocation(latitude: 0, longitude: 0, sourceDescription: nil)
        )

        #expect(resolution.trackedLineTarget == trackedTarget)
        #expect(resolution.trackedLineDistances == nil)
    }

    @Test func resolveLineTrackingEffectResolutionRecalculatesForValidTrackedLine() {
        let trackedTarget = TrackedLineTarget.drawing("5")
        let drawing = lineDrawing(id: "5")
        let resolution = resolveLineTrackingEffectResolution(
            trackedLineTarget: trackedTarget,
            trackedLineDrawing: drawing,
            currentLocation: currentLocation(latitude: 0, longitude: 0.5, sourceDescription: "gps")
        )

        #expect(resolution.trackedLineTarget == trackedTarget)
        #expect(resolution.trackedLineDistances != nil)
        #expect(formatLineTrackingDisplay(result: resolution.trackedLineDistances, drawing: drawing).contains("total:"))
    }

    @Test func savedRouteToTrackedLineTargetBuildsTrackableGeometry() throws {
        let trackedTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-7",
            routeRegionID: "region-7",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))

        #expect(resolveTrackedSavedRouteRecordingID(trackedTarget) == "route-7")
        #expect(resolveTrackedLineDrawingID(trackedTarget) == nil)
        if case let .savedRoute(_, routeRegionID, points) = trackedTarget {
            #expect(routeRegionID == "region-7")
            #expect(points == [origin, GeoPoint(latitude: 0, longitude: 1)])
        } else {
            Issue.record("expected saved route target")
        }
    }

    @Test func savedRouteToTrackedLineTargetRejectsShortRoute() {
        let trackedTarget = savedRouteToTrackedLineTarget(
            recordingID: "route-7",
            routeRegionID: "region-7",
            points: [recordedPoint(0, 0)]
        )

        #expect(trackedTarget == nil)
    }

    @Test func trackedLineResolversReportExpectedIdsAndSelectionState() throws {
        let drawingTarget = TrackedLineTarget.drawing("44")
        let savedRouteTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-44",
            routeRegionID: "region-44",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))
        let drawing = lineDrawing(id: "44")

        #expect(resolveTrackedLineDrawingID(drawingTarget) == "44")
        #expect(resolveTrackedSavedRouteRecordingID(drawingTarget) == nil)
        #expect(resolveTrackedSavedRouteRecordingID(savedRouteTarget) == "route-44")
        #expect(resolveTrackedLineDrawingID(savedRouteTarget) == nil)
        #expect(isTrackingSelectedDrawing(selectedDrawing: drawing, trackedLineTarget: drawingTarget))
        #expect(isTrackingSelectedDrawing(selectedDrawing: drawing, trackedLineTarget: savedRouteTarget) == false)
        #expect(isTrackingSavedRoute(recordingID: "route-44", trackedLineTarget: savedRouteTarget))
        #expect(isTrackingSavedRoute(recordingID: "route-44", trackedLineTarget: drawingTarget) == false)
    }

    @Test func trackedLineTargetCodableRoundTripsDrawingAndSavedRoute() throws {
        let drawingTarget = TrackedLineTarget.drawing("44")
        let savedRouteTarget = try #require(savedRouteToTrackedLineTarget(
            recordingID: "route-44",
            routeRegionID: "region-44",
            points: [recordedPoint(0, 0), recordedPoint(0, 1)]
        ))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        #expect(try decoder.decode(TrackedLineTarget.self, from: encoder.encode(drawingTarget)) == drawingTarget)
        #expect(try decoder.decode(TrackedLineTarget.self, from: encoder.encode(savedRouteTarget)) == savedRouteTarget)
    }

    @Test func formatLineTrackingDisplayUsesMeasuredTotalDistanceAndFallbacks() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 100))
        let result = LineTrackingResult(closestPoint: origin, distanceToStartMeters: 25, distanceToEndMeters: 75)

        #expect(formatLineTrackingDisplay(result: result, drawing: drawing) == "start: 25 m, end: 75 m, total: 100 m")
        #expect(formatLineTrackingDisplay(result: nil, drawing: nil) == "start: --, end: --, total: --")
    }

    private func lineDrawing(id: String = "1") -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .line,
            points: [origin, GeoPoint(latitude: 0, longitude: 1)]
        )
    }

    private func lineDrawing(_ points: GeoPoint...) -> MapDrawing {
        MapDrawing(id: "1", featureType: .line, points: points)
    }

    private func recordedPoint(_ latitude: Double, _ longitude: Double) -> RecordedTrackPoint {
        RecordedTrackPoint(latitude: latitude, longitude: longitude, timeEpochMilliseconds: 0)
    }

    private func currentLocation(
        latitude: Double,
        longitude: Double,
        sourceDescription: String?
    ) -> MapCurrentLocation {
        MapCurrentLocation(
            latitude: latitude,
            longitude: longitude,
            timestamp: Date(),
            capturedAtUptimeSeconds: 100,
            horizontalAccuracyMeters: 5,
            sourceDescription: sourceDescription
        )
    }

    private func offsetPoint(
        _ base: GeoPoint,
        eastMeters: Double = 0,
        northMeters: Double = 0
    ) -> GeoPoint {
        GeoPoint(
            latitude: base.latitude + (northMeters / 111_320),
            longitude: base.longitude + (eastMeters / (111_320 * cos(base.latitude * .pi / 180)))
        )
    }
}
