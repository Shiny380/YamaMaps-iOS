import Foundation
import UniformTypeIdentifiers

enum ExternalFileOpenKind: String, Equatable, Sendable, Codable {
    case gpx
    case geoJSON
}

struct ExternalFileOpenRequest: Equatable, Sendable, Codable {
    let requestToken: String
    let url: URL
    let kind: ExternalFileOpenKind
    let mimeType: String?
    let displayName: String?
}

struct PendingExternalFileOpenState: Equatable, Sendable, Codable {
    let pendingRequest: ExternalFileOpenRequest?
    let pendingRequestToken: String?
    let consumedRequestToken: String?
    let showConfirmDialog: Bool

    init(
        pendingRequest: ExternalFileOpenRequest? = nil,
        pendingRequestToken: String? = nil,
        consumedRequestToken: String? = nil,
        showConfirmDialog: Bool = false
    ) {
        self.pendingRequest = pendingRequest
        self.pendingRequestToken = pendingRequestToken
        self.consumedRequestToken = consumedRequestToken
        self.showConfirmDialog = showConfirmDialog
    }
}

struct PendingExternalFileOpenTokenState: Equatable, Sendable, Codable {
    let pendingRequestToken: String?
    let consumedRequestToken: String?
    let showConfirmDialog: Bool

    init(
        pendingRequestToken: String? = nil,
        consumedRequestToken: String? = nil,
        showConfirmDialog: Bool = false
    ) {
        self.pendingRequestToken = pendingRequestToken
        self.consumedRequestToken = consumedRequestToken
        self.showConfirmDialog = showConfirmDialog
    }
}

enum PendingExternalFileOpenGateAction: String, Equatable, Sendable, Codable {
    case none
    case rejectSignInRequired
    case waitForReadiness
    case showConfirm
}

struct PendingExternalFileOpenGateResult: Equatable, Sendable {
    let state: PendingExternalFileOpenState
    let action: PendingExternalFileOpenGateAction
}

struct ConfirmPendingExternalFileOpenResult: Equatable, Sendable {
    let state: PendingExternalFileOpenState
    let confirmedRequest: ExternalFileOpenRequest?
}

struct ConfirmPendingExternalFileOpenTokenResult: Equatable, Sendable {
    let state: PendingExternalFileOpenTokenState
    let confirmedRequestToken: String?
}

private extension PendingExternalFileOpenState {
    var tokenState: PendingExternalFileOpenTokenState {
        PendingExternalFileOpenTokenState(
            pendingRequestToken: pendingRequestToken,
            consumedRequestToken: consumedRequestToken,
            showConfirmDialog: showConfirmDialog
        )
    }

    func applying(tokenState: PendingExternalFileOpenTokenState) -> PendingExternalFileOpenState {
        PendingExternalFileOpenState(
            pendingRequest: pendingRequest,
            pendingRequestToken: tokenState.pendingRequestToken,
            consumedRequestToken: tokenState.consumedRequestToken,
            showConfirmDialog: tokenState.showConfirmDialog
        )
    }

    func replacingPendingRequest(_ pendingRequest: ExternalFileOpenRequest?) -> PendingExternalFileOpenState {
        PendingExternalFileOpenState(
            pendingRequest: pendingRequest,
            pendingRequestToken: pendingRequestToken,
            consumedRequestToken: consumedRequestToken,
            showConfirmDialog: showConfirmDialog
        )
    }
}

private extension PendingExternalFileOpenGateResult {
    var tokenState: PendingExternalFileOpenTokenState {
        PendingExternalFileOpenTokenState(
            pendingRequestToken: state.pendingRequestToken,
            consumedRequestToken: state.consumedRequestToken,
            showConfirmDialog: state.showConfirmDialog
        )
    }
}

enum LibraryImportTab: String, Equatable, Sendable, Codable {
    case activities
    case plans
}

struct LibraryImportRoute: Equatable, Sendable, Codable {
    let kind: ExternalFileOpenKind
    let tab: LibraryImportTab
}

enum LibraryImportSupport {
    static let supportedContentTypes: [UTType] = [
        UTType(filenameExtension: "geojson") ?? .json,
        UTType(filenameExtension: "gpx") ?? .xml,
    ]

    static let unsupportedMessage = "Unsupported file type. Import .gpx or .geojson."
}

enum ExternalGeoJSONImportAction: Equatable, Sendable {
    case none
    case openTargetRegion
    case showError(String)
}

enum RegionOpenByIDResult: Equatable, Sendable {
    case online
    case offline
    case unresolved
}

func parseExternalFileOpenRequest(
    action: String?,
    url: URL?,
    mimeType: String?
) -> ExternalFileOpenRequest? {
    guard normalizeExternalFileOpenAction(action) == "view",
          let url,
          let kind = resolveExternalFileOpenKind(mimeType: mimeType, lastPathComponent: url.lastPathComponent) else {
        return nil
    }

    return ExternalFileOpenRequest(
        requestToken: buildExternalFileOpenRequestToken(
            action: action,
            url: url,
            kind: kind,
            mimeType: mimeType
        ),
        url: url,
        kind: kind,
        mimeType: mimeType,
        displayName: resolveExternalFileDisplayName(url.lastPathComponent)
    )
}

func isUnsupportedExternalFileOpen(
    action: String?,
    url: URL?,
    mimeType: String?
) -> Bool {
    guard normalizeExternalFileOpenAction(action) == "view",
          let url else {
        return false
    }
    return resolveExternalFileOpenKind(mimeType: mimeType, lastPathComponent: url.lastPathComponent) == nil
}

func enqueuePendingExternalFileOpenToken(
    state: PendingExternalFileOpenTokenState,
    requestToken: String?
) -> PendingExternalFileOpenTokenState {
    guard let requestToken, requestToken != state.consumedRequestToken else {
        return state
    }
    return PendingExternalFileOpenTokenState(
        pendingRequestToken: requestToken,
        consumedRequestToken: state.consumedRequestToken,
        showConfirmDialog: false
    )
}

func advancePendingExternalFileOpenTokenGate(
    state: PendingExternalFileOpenTokenState,
    userID: String?,
    hasReadyRootRegion: Bool
) -> PendingExternalFileOpenGateResult {
    guard let requestToken = state.pendingRequestToken else {
        return PendingExternalFileOpenGateResult(
            state: PendingExternalFileOpenState(
                pendingRequestToken: state.pendingRequestToken,
                consumedRequestToken: state.consumedRequestToken,
                showConfirmDialog: state.showConfirmDialog
            ),
            action: .none
        )
    }
    if requestToken == state.consumedRequestToken {
        return PendingExternalFileOpenGateResult(
            state: PendingExternalFileOpenState(
                pendingRequestToken: state.pendingRequestToken,
                consumedRequestToken: state.consumedRequestToken,
                showConfirmDialog: state.showConfirmDialog
            ),
            action: .none
        )
    }
    if userID == nil {
        return PendingExternalFileOpenGateResult(
            state: PendingExternalFileOpenState(
                pendingRequestToken: nil,
                consumedRequestToken: requestToken,
                showConfirmDialog: false
            ),
            action: .rejectSignInRequired
        )
    }
    if !hasReadyRootRegion {
        return PendingExternalFileOpenGateResult(
            state: PendingExternalFileOpenState(
                pendingRequestToken: state.pendingRequestToken,
                consumedRequestToken: state.consumedRequestToken,
                showConfirmDialog: state.showConfirmDialog
            ),
            action: .waitForReadiness
        )
    }
    if !state.showConfirmDialog {
        return PendingExternalFileOpenGateResult(
            state: PendingExternalFileOpenState(
                pendingRequestToken: state.pendingRequestToken,
                consumedRequestToken: state.consumedRequestToken,
                showConfirmDialog: true
            ),
            action: .showConfirm
        )
    }
    return PendingExternalFileOpenGateResult(
        state: PendingExternalFileOpenState(
            pendingRequestToken: state.pendingRequestToken,
            consumedRequestToken: state.consumedRequestToken,
            showConfirmDialog: state.showConfirmDialog
        ),
        action: .none
    )
}

func clearPendingExternalFileOpenToken(
    _ state: PendingExternalFileOpenTokenState
) -> PendingExternalFileOpenTokenState {
    PendingExternalFileOpenTokenState(
        pendingRequestToken: nil,
        consumedRequestToken: state.pendingRequestToken ?? state.consumedRequestToken,
        showConfirmDialog: false
    )
}

func confirmPendingExternalFileOpenToken(
    _ state: PendingExternalFileOpenTokenState
) -> ConfirmPendingExternalFileOpenTokenResult {
    ConfirmPendingExternalFileOpenTokenResult(
        state: PendingExternalFileOpenTokenState(
            pendingRequestToken: nil,
            consumedRequestToken: state.pendingRequestToken ?? state.consumedRequestToken,
            showConfirmDialog: false
        ),
        confirmedRequestToken: state.pendingRequestToken
    )
}

func enqueuePendingExternalFileOpenRequest(
    state: PendingExternalFileOpenState,
    request: ExternalFileOpenRequest?
) -> PendingExternalFileOpenState {
    let previousTokenState = state.tokenState
    let tokenState = enqueuePendingExternalFileOpenToken(
        state: previousTokenState,
        requestToken: request?.requestToken
    )
    if request == nil || tokenState == previousTokenState {
        return state
    }
    return state
        .replacingPendingRequest(request)
        .applying(tokenState: tokenState)
}

func advancePendingExternalFileOpenGate(
    state: PendingExternalFileOpenState,
    userID: String?,
    hasReadyRootRegion: Bool
) -> PendingExternalFileOpenGateResult {
    let tokenResult = advancePendingExternalFileOpenTokenGate(
        state: state.tokenState,
        userID: userID,
        hasReadyRootRegion: hasReadyRootRegion
    )
    let nextState = state
        .applying(tokenState: tokenResult.tokenState)
        .replacingPendingRequest(
            tokenResult.action == .rejectSignInRequired ? nil : state.pendingRequest
        )
    return PendingExternalFileOpenGateResult(state: nextState, action: tokenResult.action)
}

func clearPendingExternalFileOpenRequest(
    state: PendingExternalFileOpenState
) -> PendingExternalFileOpenState {
    let tokenState = clearPendingExternalFileOpenToken(state.tokenState)
    return state
        .replacingPendingRequest(nil)
        .applying(tokenState: tokenState)
}

func confirmPendingExternalFileOpenRequest(
    state: PendingExternalFileOpenState
) -> ConfirmPendingExternalFileOpenResult {
    let tokenResult = confirmPendingExternalFileOpenToken(state.tokenState)
    return ConfirmPendingExternalFileOpenResult(
        state: state
            .replacingPendingRequest(nil)
            .applying(tokenState: tokenResult.state),
        confirmedRequest: state.pendingRequest
    )
}

func consumeConfirmedExternalFileOpenRequest(
    confirmedRequest: ExternalFileOpenRequest?,
    requestToken: String
) -> ExternalFileOpenRequest? {
    confirmedRequest?.requestToken == requestToken ? nil : confirmedRequest
}

func resolveExternalFileOpenKind(
    mimeType: String?,
    lastPathComponent: String?
) -> ExternalFileOpenKind? {
    let normalizedMimeType = mimeType?
        .split(separator: ";", maxSplits: 1)
        .first
        .map(String.init)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()

    switch normalizedMimeType {
    case "application/gpx+xml":
        return .gpx
    case "application/xml", "text/xml":
        if resolveExternalFileExtension(lastPathComponent) == "gpx" {
            return .gpx
        }
    case "application/geo+json":
        return .geoJSON
    case "application/json":
        if resolveExternalFileExtension(lastPathComponent) == "geojson" {
            return .geoJSON
        }
    default:
        break
    }

    switch resolveExternalFileExtension(lastPathComponent) {
    case "gpx":
        return .gpx
    case "geojson":
        return .geoJSON
    default:
        return nil
    }
}

func resolveExternalFileDisplayName(_ lastPathComponent: String?) -> String? {
    lastPathComponent?.split(separator: "/").last.map(String.init)
}

func externalFileOpenDisplayLabel(_ kind: ExternalFileOpenKind) -> String {
    switch kind {
    case .gpx:
        "GPX"
    case .geoJSON:
        "GeoJSON"
    }
}

func signInRequiredExternalFileOpenMessage(_ request: ExternalFileOpenRequest?) -> String {
    let fileName = request?.displayName ?? request.map { externalFileOpenDisplayLabel($0.kind) } ?? "file"
    return "Sign in required to open \(fileName) file."
}

func resolveLibraryImportRoute(
    mimeType: String?,
    displayName: String?,
    lastPathComponent: String?
) -> LibraryImportRoute? {
    guard let kind = resolveExternalFileOpenKind(
        mimeType: mimeType,
        lastPathComponent: displayName ?? lastPathComponent
    ) else {
        return nil
    }

    return LibraryImportRoute(
        kind: kind,
        tab: kind == .gpx ? .activities : .plans
    )
}

func resolveExternalGeoJSONImportAction(
    targetRegionID: String,
    activeCanvasRegionID: String?,
    openResult: RegionOpenByIDResult?
) -> ExternalGeoJSONImportAction {
    if targetRegionID == activeCanvasRegionID {
        return .none
    }

    switch openResult {
    case .online, .offline:
        return .openTargetRegion
    case .unresolved:
        return .showError("Imported GeoJSON region not available in app.")
    case nil:
        return .none
    }
}

func geoJSONImportSuccessMessage(
    savedCanvasName: String,
    targetRegionID: String,
    activeCanvasRegionID: String?,
    skippedFeatureCount: Int
) -> String {
    let importSummary = sharedMapImportSuccessSummary(
        importedItemName: savedCanvasName,
        targetRegionID: targetRegionID,
        activeRegionID: activeCanvasRegionID
    )
    guard skippedFeatureCount > 0 else {
        return importSummary
    }

    let featureLabel = skippedFeatureCount == 1 ? "feature" : "features"
    return "\(importSummary) Skipped \(skippedFeatureCount) \(featureLabel)."
}

private func buildExternalFileOpenRequestToken(
    action: String?,
    url: URL,
    kind: ExternalFileOpenKind,
    mimeType: String?
) -> String {
    [
        action ?? "",
        externalFileOpenKindToken(kind),
        mimeType ?? "",
        normalizeExternalFileOpenRequestURL(url)
    ].joined(separator: "|")
}

private func normalizeExternalFileOpenRequestURL(_ url: URL) -> String {
    guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
        return url.absoluteString
    }
    components.scheme = components.scheme?.lowercased()
    return components.string ?? url.absoluteString
}

private func externalFileOpenKindToken(_ kind: ExternalFileOpenKind) -> String {
    switch kind {
    case .gpx:
        return "GPX"
    case .geoJSON:
        return "GEOJSON"
    }
}

private func normalizeExternalFileOpenAction(_ action: String?) -> String? {
    action?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
        .nilIfEmpty
}

private func resolveExternalFileExtension(_ lastPathComponent: String?) -> String? {
    guard let displayName = resolveExternalFileDisplayName(lastPathComponent) else {
        return nil
    }
    let components = displayName.split(separator: ".", omittingEmptySubsequences: false)
    guard components.count > 1 else {
        return nil
    }
    return String(components.last ?? "")
        .lowercased()
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .nilIfEmpty
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
