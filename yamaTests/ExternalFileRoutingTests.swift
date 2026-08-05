import Foundation
import Testing
import UniformTypeIdentifiers
@testable import yama

struct ExternalFileRoutingTests {
    @Test func resolveExternalFileOpenKindRecognizesGPXAndGeoJSON() {
        #expect(resolveExternalFileOpenKind(mimeType: "application/gpx+xml", lastPathComponent: "track.bin") == .gpx)
        #expect(resolveExternalFileOpenKind(mimeType: "application/xml", lastPathComponent: "track.gpx") == .gpx)
        #expect(resolveExternalFileOpenKind(mimeType: "application/xml", lastPathComponent: "track.bin") == nil)
        #expect(resolveExternalFileOpenKind(mimeType: "application/geo+json", lastPathComponent: "canvas.json") == .geoJSON)
        #expect(resolveExternalFileOpenKind(mimeType: "application/json", lastPathComponent: "canvas.geojson") == .geoJSON)
        #expect(resolveExternalFileOpenKind(mimeType: "application/json", lastPathComponent: "canvas.json") == nil)
    }

    @Test func parseExternalFileOpenRequestRequiresViewActionAndBuildsAndroidStyleToken() {
        let url = URL(string: "file:///picked/folder/track.gpx")!

        let request = parseExternalFileOpenRequest(
            action: "view",
            url: url,
            mimeType: "application/xml"
        )

        #expect(request?.kind == .gpx)
        #expect(request?.displayName == "track.gpx")
        #expect(request?.requestToken == "view|GPX|application/xml|file:///picked/folder/track.gpx")

        let uppercasedActionRequest = parseExternalFileOpenRequest(
            action: "VIEW",
            url: url,
            mimeType: "application/xml"
        )
        #expect(uppercasedActionRequest?.requestToken == "VIEW|GPX|application/xml|file:///picked/folder/track.gpx")
        #expect(parseExternalFileOpenRequest(action: "edit", url: url, mimeType: "application/xml") == nil)
    }

    @Test func externalFileOpenRequestTokenNormalizesSchemeWithoutStandardizingPath() {
        let url = URL(string: "FILE:///picked/../picked/folder/track.gpx")!

        let request = parseExternalFileOpenRequest(
            action: "view",
            url: url,
            mimeType: "application/xml"
        )

        #expect(request?.requestToken == "view|GPX|application/xml|file:///picked/../picked/folder/track.gpx")
    }

    @Test func unsupportedExternalFileOpenMatchesAndroidActionGuard() {
        let url = URL(string: "file:///picked/readme.txt")!

        #expect(isUnsupportedExternalFileOpen(action: "view", url: url, mimeType: "text/plain"))
        #expect(isUnsupportedExternalFileOpen(action: "edit", url: url, mimeType: "text/plain") == false)
    }

    @Test func externalFileOpenTokenGateMatchesAndroidDedupeAndConfirmFlow() {
        let initial = enqueuePendingExternalFileOpenToken(
            state: PendingExternalFileOpenTokenState(),
            requestToken: "req-1"
        )
        #expect(initial.pendingRequestToken == "req-1")
        #expect(initial.showConfirmDialog == false)

        let waiting = advancePendingExternalFileOpenTokenGate(
            state: initial,
            userID: "user-1",
            hasReadyRootRegion: false
        )
        #expect(waiting.action == .waitForReadiness)
        #expect(waiting.state.pendingRequestToken == "req-1")

        let confirming = advancePendingExternalFileOpenTokenGate(
            state: initial,
            userID: "user-1",
            hasReadyRootRegion: true
        )
        #expect(confirming.action == .showConfirm)
        #expect(confirming.state.showConfirmDialog)

        let confirmed = confirmPendingExternalFileOpenToken(
            PendingExternalFileOpenTokenState(
                pendingRequestToken: confirming.state.pendingRequestToken,
                consumedRequestToken: confirming.state.consumedRequestToken,
                showConfirmDialog: confirming.state.showConfirmDialog
            )
        )
        #expect(confirmed.confirmedRequestToken == "req-1")
        #expect(confirmed.state.pendingRequestToken == nil)
        #expect(confirmed.state.consumedRequestToken == "req-1")

        let duplicateIgnored = enqueuePendingExternalFileOpenToken(
            state: confirmed.state,
            requestToken: "req-1"
        )
        #expect(duplicateIgnored == confirmed.state)

        let cleared = clearPendingExternalFileOpenToken(
            PendingExternalFileOpenTokenState(
                pendingRequestToken: "req-2",
                consumedRequestToken: nil,
                showConfirmDialog: true
            )
        )
        #expect(cleared.pendingRequestToken == nil)
        #expect(cleared.consumedRequestToken == "req-2")
        #expect(cleared.showConfirmDialog == false)
    }

    @Test func externalFileOpenRequestStateRejectsLoggedOutWaitsForReadinessAndConfirmsPendingRequest() {
        let request = ExternalFileOpenRequest(
            requestToken: "req-1",
            url: URL(string: "file:///picked/canvas.geojson")!,
            kind: .geoJSON,
            mimeType: "application/geo+json",
            displayName: "canvas.geojson"
        )

        let enqueued = enqueuePendingExternalFileOpenRequest(
            state: PendingExternalFileOpenState(),
            request: request
        )
        #expect(enqueued.pendingRequest == request)
        #expect(enqueued.pendingRequestToken == "req-1")

        let waiting = advancePendingExternalFileOpenGate(
            state: enqueued,
            userID: "user-1",
            hasReadyRootRegion: false
        )
        #expect(waiting.action == .waitForReadiness)
        #expect(waiting.state.pendingRequest == request)
        #expect(waiting.state.showConfirmDialog == false)

        let rejected = advancePendingExternalFileOpenGate(
            state: enqueued,
            userID: nil,
            hasReadyRootRegion: true
        )
        #expect(rejected.action == .rejectSignInRequired)
        #expect(rejected.state.pendingRequest == nil)
        #expect(rejected.state.consumedRequestToken == "req-1")

        let ready = advancePendingExternalFileOpenGate(
            state: enqueued,
            userID: "user-1",
            hasReadyRootRegion: true
        )
        #expect(ready.action == .showConfirm)
        #expect(ready.state.showConfirmDialog)

        let confirmResult = confirmPendingExternalFileOpenRequest(state: ready.state)
        #expect(confirmResult.confirmedRequest == request)
        #expect(confirmResult.state.pendingRequest == nil)
        #expect(confirmResult.state.consumedRequestToken == "req-1")
        #expect(consumeConfirmedExternalFileOpenRequest(confirmedRequest: request, requestToken: "req-1") == nil)
        #expect(consumeConfirmedExternalFileOpenRequest(confirmedRequest: request, requestToken: "req-2") == request)
    }

    @Test func signInRequiredExternalFileOpenMessageUsesDisplayNameOrKind() {
        let request = ExternalFileOpenRequest(
            requestToken: "req-1",
            url: URL(string: "file:///picked/canvas.geojson")!,
            kind: .geoJSON,
            mimeType: nil,
            displayName: "canvas.geojson"
        )

        #expect(signInRequiredExternalFileOpenMessage(request) == "Sign in required to open canvas.geojson file.")
        #expect(signInRequiredExternalFileOpenMessage(nil) == "Sign in required to open file file.")
    }

    @Test func resolveExternalFileDisplayNameStripsFolderPrefixes() {
        #expect(resolveExternalFileDisplayName("folder/track.gpx") == "track.gpx")
        #expect(resolveExternalFileDisplayName("picked/canvas.geojson") == "canvas.geojson")
    }

    @Test func libraryImportSupportMatchesAndroidPickerContract() {
        #expect(LibraryImportSupport.unsupportedMessage == "Unsupported file type. Import .gpx or .geojson.")
        #expect(
            LibraryImportSupport.supportedContentTypes == [
                UTType(filenameExtension: "geojson") ?? .json,
                UTType(filenameExtension: "gpx") ?? .xml,
            ]
        )
    }

    @Test func resolveLibraryImportRouteRoutesStrongMimeTypesToActivitiesAndPlans() {
        #expect(
            resolveLibraryImportRoute(
                mimeType: "application/gpx+xml",
                displayName: "morning-ride.gpx",
                lastPathComponent: nil
            ) == LibraryImportRoute(kind: .gpx, tab: .activities)
        )
        #expect(
            resolveLibraryImportRoute(
                mimeType: "application/geo+json",
                displayName: "route-notes.geojson",
                lastPathComponent: nil
            ) == LibraryImportRoute(kind: .geoJSON, tab: .plans)
        )
    }

    @Test func resolveLibraryImportRouteUsesDisplayNameAndFallsBackToPathSegment() {
        #expect(
            resolveLibraryImportRoute(
                mimeType: "application/xml",
                displayName: "folder-track.gpx",
                lastPathComponent: "ignored.bin"
            ) == LibraryImportRoute(kind: .gpx, tab: .activities)
        )
        #expect(
            resolveLibraryImportRoute(
                mimeType: "text/plain",
                displayName: nil,
                lastPathComponent: "picked/canvas.geojson"
            ) == LibraryImportRoute(kind: .geoJSON, tab: .plans)
        )
        #expect(resolveLibraryImportRoute(mimeType: "text/plain", displayName: "notes.txt", lastPathComponent: nil) == nil)
    }

    @Test func resolveExternalGeoJSONImportActionMatchesAndroidOutcomes() {
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-1", activeCanvasRegionID: "region-1", openResult: nil) == .none)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: nil) == .none)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .online) == .openTargetRegion)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .offline) == .openTargetRegion)
        #expect(resolveExternalGeoJSONImportAction(targetRegionID: "region-2", activeCanvasRegionID: "region-1", openResult: .unresolved) == .showError("Imported GeoJSON region not available in app."))
    }

    @Test func geoJSONImportSuccessMessageMatchesAndroidFormatting() {
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-1",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 0
            ) == "Imported Creek survey."
        )
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-2",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 1
            ) == "Imported Creek survey into region region-2. Skipped 1 feature."
        )
        #expect(
            geoJSONImportSuccessMessage(
                savedCanvasName: "Creek survey",
                targetRegionID: "region-2",
                activeCanvasRegionID: "region-1",
                skippedFeatureCount: 3
            ) == "Imported Creek survey into region region-2. Skipped 3 features."
        )
    }

    @Test func sharedMapImportSuccessSummaryAndErrorMessagesMatchSharedContract() {
        #expect(
            sharedMapImportSuccessSummary(
                importedItemName: "Picked Track",
                targetRegionID: "region-2",
                activeRegionID: "region-1"
            ) == "Imported Picked Track into region region-2."
        )
        #expect(
            sharedMapImportErrorMessage(GeoJSONImportError.missingRegionID, kind: .geoJSON)
            == "GeoJSON import requires metadata.regionId."
        )
        #expect(
            sharedMapImportErrorMessage(GeoJSONImportError.regionNotAvailable, kind: .geoJSON)
            == "Imported GeoJSON region not available in app."
        )
        #expect(
            sharedMapImportErrorMessage(CanvasDocumentIOError.unableToOpenSelectedFile, kind: .geoJSON)
            == "Unable to open the selected file."
        )
        #expect(
            sharedMapImportErrorMessage(RecordingGPXRepositoryError.noValidTrackPoints, kind: .gpx)
            == "GPX file does not contain valid track points"
        )
        #expect(
            sharedMapImportErrorMessage(RecordingImportFlowError.unableToOpenSelectedFile, kind: .gpx)
            == "Unable to open the selected file."
        )
    }
}
