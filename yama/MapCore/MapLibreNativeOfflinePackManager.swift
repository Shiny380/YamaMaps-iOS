import Foundation
#if canImport(MapLibre)
import CoreLocation
@preconcurrency import MapLibre

func shouldUseCachedPackSnapshot(
    hasLoadedFreshPackSnapshot: Bool,
    cachedPacks: [Any]?
) -> Bool {
    hasLoadedFreshPackSnapshot && cachedPacks != nil
}

func shouldFinishReloadedPackSnapshot(
    changeKind: NSKeyValueChange?,
    packs: [Any]?
) -> Bool {
    changeKind == .setting && packs != nil
}

final class MapLibreNativeOfflinePackManager: @unchecked Sendable, NativeOfflinePackManaging {
    private let storage: MLNOfflineStorage
    @MainActor private var deletingPackIDs: Set<String> = []
    @MainActor private var progressSessionsByPackID: [String: [UUID: OfflinePackProgressSession]] = [:]
    @MainActor private var statusRequestsByPackID: [String: [UUID: OfflinePackStatusRequestBox]] = [:]
    @MainActor private var hasLoadedFreshPackSnapshot = false

    init(storage: MLNOfflineStorage = .shared) {
        self.storage = storage
    }

    func listPacks() async throws -> [NativeOfflinePackRecord] {
        let packs = await loadPacks()
        return packs.compactMap { nativeOfflinePackRecord(from: $0) }
    }

    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? {
        guard let normalizedID = normalizedPackID(nativePackID),
              let pack = await pack(for: normalizedID) else {
            return nil
        }
        return await requestStatus(for: pack, nativePackID: normalizedID)
    }

    func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> {
        AsyncStream { continuation in
            guard let normalizedID = normalizedPackID(nativePackID) else {
                continuation.finish()
                return
            }

            var session: OfflinePackProgressSession?
            let task = Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                guard !Task.isCancelled,
                      !self.deletingPackIDs.contains(normalizedID),
                      let pack = await self.pack(for: normalizedID) else {
                    continuation.finish()
                    return
                }
                guard !Task.isCancelled,
                      !self.deletingPackIDs.contains(normalizedID) else {
                    continuation.finish()
                    return
                }

                let progressSession = OfflinePackProgressSession(
                    continuation: continuation
                )
                progressSession.onFinish = { @MainActor [weak self, weak progressSession] in
                    guard let self, let progressSession else {
                        return
                    }
                    self.removeProgressSession(withID: progressSession.id, for: normalizedID)
                }
                self.registerProgressSession(progressSession, for: normalizedID)
                progressSession.install(on: pack)
                session = progressSession

                _ = safelyPerformObjectiveCMessage {
                    pack.requestProgress()
                }
                progressSession.yieldCurrentStatus(from: pack)
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
                Task { @MainActor in
                    session?.finish()
                }
            }
        }
    }

    func activatePack(nativePackID: String) async {
        guard let normalizedID = normalizedPackID(nativePackID),
              let pack = await pack(for: normalizedID) else {
            return
        }
        await MainActor.run {
            _ = safelyPerformObjectiveCMessage {
                pack.resume()
            }
        }
    }

    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord {
        guard let styleURL = URL(string: request.styleURI) else {
            throw NativeOfflinePackManagerError.invalidStyleURI
        }
        let metadataData = try metadataData(from: request.metadataJSON)

        let region = await MainActor.run {
            MLNTilePyramidOfflineRegion(
                styleURL: styleURL,
                bounds: request.bounds.mapLibreCoordinateBounds,
                fromZoomLevel: request.minZoom,
                toZoomLevel: request.maxZoom
            )
        }

        let pack = try await addPack(region: region, context: metadataData)
        guard let record = nativeOfflinePackRecord(from: pack, fallbackNativePackID: request.nativePackID) else {
            throw NativeOfflinePackManagerError.createFailed("Created offline pack became invalid before metadata could be read.")
        }
        return record
    }

    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {
        guard let normalizedID = normalizedPackID(nativePackID),
              let pack = await pack(for: normalizedID) else {
            throw NativeOfflinePackManagerError.packNotFound
        }
        let metadataData = try metadataData(from: metadataJSON)
        try await updateContext(metadataData, for: pack)
    }

    func deletePack(nativePackID: String) async throws {
        guard let normalizedID = normalizedPackID(nativePackID) else {
            throw NativeOfflinePackManagerError.packNotFound
        }

        await MainActor.run {
            beginDeletingPack(withID: normalizedID)
        }

        do {
            guard let pack = await pack(for: normalizedID, allowDeleting: true) else {
                throw NativeOfflinePackManagerError.packNotFound
            }
            try await remove(pack: pack)
            await MainActor.run {
                hasLoadedFreshPackSnapshot = false
                finishDeletingPack(withID: normalizedID)
            }
        } catch {
            await MainActor.run {
                finishDeletingPack(withID: normalizedID)
            }
            throw error
        }
    }

    @MainActor
    private func updateContext(_ metadataData: Data, for pack: MLNOfflinePack) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pack.setContext(metadataData) { error in
                if let error {
                    continuation.resume(throwing: NativeOfflinePackManagerError.updateFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    @MainActor
    private func remove(pack: MLNOfflinePack) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            storage.removePack(pack) { error in
                if let error {
                    continuation.resume(throwing: NativeOfflinePackManagerError.deleteFailed(error.localizedDescription))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    @MainActor
    private func pack(for nativePackID: String, allowDeleting: Bool = false) async -> MLNOfflinePack? {
        guard let normalizedID = normalizedPackID(nativePackID) else {
            return nil
        }
        guard allowDeleting || !deletingPackIDs.contains(normalizedID) else {
            return nil
        }

        let packs = await loadPacks()
        return packs.first { pack in
            safeNativePackID(from: pack) == normalizedID
        }
    }

    @MainActor
    private func loadPacks() async -> [MLNOfflinePack] {
        if shouldUseCachedPackSnapshot(
            hasLoadedFreshPackSnapshot: hasLoadedFreshPackSnapshot,
            cachedPacks: storage.packs
        ), let packs = storage.packs {
            return packs
        }

        let packs = await reloadPacks()
        hasLoadedFreshPackSnapshot = true
        return packs
    }

    @MainActor
    private func reloadPacks() async -> [MLNOfflinePack] {
        let holder = KVOObservationHolder()
        return await withCheckedContinuation { continuation in
            var didResume = false
            let finish: ([MLNOfflinePack]) -> Void = { packs in
                guard !didResume else {
                    return
                }
                didResume = true
                holder.invalidate()
                continuation.resume(returning: packs)
            }

            holder.observations = [
                storage.observe(\.packs, options: [.new]) { _, change in
                    guard shouldFinishReloadedPackSnapshot(
                        changeKind: change.kind,
                        packs: self.storage.packs
                    ), let packs = self.storage.packs else {
                        return
                    }
                    finish(packs)
                }
            ]

            storage.reloadPacks()

            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard let packs = self.storage.packs else {
                    return
                }
                finish(packs)
            }
        }
    }

    @MainActor
    private func requestStatus(for pack: MLNOfflinePack, nativePackID: String) async -> NativeOfflinePackStatus? {
        guard !deletingPackIDs.contains(nativePackID) else {
            return nil
        }

        guard let initialState = safePackState(from: pack) else {
            return nil
        }

        if initialState != .unknown {
            return nativeOfflinePackStatus(from: pack)
        }

        let request = OfflinePackStatusRequestBox()
        request.onFinish = { @MainActor [weak self, weak request] in
            guard let self, let request else {
                return
            }
            self.removeStatusRequest(withID: request.id, for: nativePackID)
        }
        registerStatusRequest(request, for: nativePackID)

        return await withCheckedContinuation { continuation in
            let finishWithCurrentStatus: () -> Void = {
                request.finish {
                    nativeOfflinePackStatus(from: pack)
                }
            }

            request.continuation = continuation
            request.observations = [
                pack.observe(\.progress, options: [.new]) { _, _ in
                    Task { @MainActor in
                        finishWithCurrentStatus()
                    }
                },
                pack.observe(\.state, options: [.new]) { _, _ in
                    Task { @MainActor in
                        guard request.isActive else {
                            return
                        }
                        guard let state = safePackState(from: pack),
                              state != .unknown else {
                            return
                        }
                        finishWithCurrentStatus()
                    }
                }
            ]

            _ = safelyPerformObjectiveCMessage {
                pack.requestProgress()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Task { @MainActor in
                    finishWithCurrentStatus()
                }
            }
        }
    }

    @MainActor
    private func beginDeletingPack(withID nativePackID: String) {
        deletingPackIDs.insert(nativePackID)

        if let progressSessions = progressSessionsByPackID.removeValue(forKey: nativePackID)?.values {
            progressSessions.forEach { $0.finish() }
        }

        if let statusRequests = statusRequestsByPackID.removeValue(forKey: nativePackID)?.values {
            statusRequests.forEach { $0.finish(returning: nil) }
        }
    }

    @MainActor
    private func finishDeletingPack(withID nativePackID: String) {
        deletingPackIDs.remove(nativePackID)
    }

    @MainActor
    private func registerProgressSession(_ session: OfflinePackProgressSession, for nativePackID: String) {
        var sessions = progressSessionsByPackID[nativePackID] ?? [:]
        sessions[session.id] = session
        progressSessionsByPackID[nativePackID] = sessions
    }

    @MainActor
    private func removeProgressSession(withID sessionID: UUID, for nativePackID: String) {
        guard var sessions = progressSessionsByPackID[nativePackID] else {
            return
        }
        sessions.removeValue(forKey: sessionID)
        progressSessionsByPackID[nativePackID] = sessions.isEmpty ? nil : sessions
    }

    @MainActor
    private func registerStatusRequest(_ request: OfflinePackStatusRequestBox, for nativePackID: String) {
        var requests = statusRequestsByPackID[nativePackID] ?? [:]
        requests[request.id] = request
        statusRequestsByPackID[nativePackID] = requests
    }

    @MainActor
    private func removeStatusRequest(withID requestID: UUID, for nativePackID: String) {
        guard var requests = statusRequestsByPackID[nativePackID] else {
            return
        }
        requests.removeValue(forKey: requestID)
        statusRequestsByPackID[nativePackID] = requests.isEmpty ? nil : requests
    }

    private func addPack(region: MLNTilePyramidOfflineRegion, context: Data) async throws -> MLNOfflinePack {
        do {
            return try await storage.addPack(for: region, withContext: context)
        } catch {
            throw NativeOfflinePackManagerError.createFailed(error.localizedDescription)
        }
    }

    private func metadataData(from metadataJSON: String) throws -> Data {
        guard let metadataData = metadataJSON.data(using: .utf8) else {
            throw NativeOfflinePackManagerError.metadataEncodingFailed
        }
        return metadataData
    }

    private func normalizedPackID(_ nativePackID: String) -> String? {
        let normalizedID = nativePackID.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedID.isEmpty ? nil : normalizedID
    }
}

private final class KVOObservationHolder {
    var observations: [NSKeyValueObservation] = []

    func invalidate() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
    }
}

@MainActor
private final class OfflinePackProgressSession {
    let id = UUID()
    let continuation: AsyncStream<NativeOfflinePackStatus>.Continuation
    var observations: [NSKeyValueObservation] = []
    var isActive = true
    var onFinish: (@MainActor () -> Void)?

    init(continuation: AsyncStream<NativeOfflinePackStatus>.Continuation) {
        self.continuation = continuation
    }

    func install(on pack: MLNOfflinePack) {
        observations = [
            pack.observe(\.progress, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.yieldCurrentStatus(from: pack)
                }
            },
            pack.observe(\.state, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.yieldCurrentStatus(from: pack)
                }
            }
        ]
    }

    func yieldCurrentStatus(from pack: MLNOfflinePack) {
        guard isActive,
              let status = nativeOfflinePackStatus(from: pack) else {
            finish()
            return
        }
        _ = continuation.yield(status)
    }

    func finish() {
        guard isActive else {
            return
        }
        isActive = false
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        continuation.finish()
        let onFinish = self.onFinish
        self.onFinish = nil
        onFinish?()
    }
}

@MainActor
private final class OfflinePackStatusRequestBox {
    let id = UUID()
    var observations: [NSKeyValueObservation] = []
    var continuation: CheckedContinuation<NativeOfflinePackStatus?, Never>?
    var isActive = true
    var onFinish: (@MainActor () -> Void)?

    func finish(returning status: NativeOfflinePackStatus?) {
        guard isActive else {
            return
        }
        isActive = false
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        let continuation = self.continuation
        self.continuation = nil
        let onFinish = self.onFinish
        self.onFinish = nil
        continuation?.resume(returning: status)
        onFinish?()
    }

    func finish(_ statusProvider: () -> NativeOfflinePackStatus?) {
        guard isActive else {
            return
        }
        finish(returning: statusProvider())
    }
}

func resolvedNativePackID(metadataJSON: String?, fallbackNativePackID: String) -> String {
    decodeOfflineRegionMetadata(metadataJSON)?.regionID
        ?? fallbackNativePackID.trimmingCharacters(in: .whitespacesAndNewlines)
}

func nativeOfflinePackStatus(
    completedResourceCount: Int,
    requiredResourceCount: Int,
    stateIsComplete: Bool
) -> NativeOfflinePackStatus {
    NativeOfflinePackStatus(
        completedResourceCount: completedResourceCount,
        requiredResourceCount: requiredResourceCount,
        isComplete: stateIsComplete || (requiredResourceCount > 0 && completedResourceCount >= requiredResourceCount)
    )
}

private func nativeOfflinePackRecord(
    from pack: MLNOfflinePack,
    fallbackNativePackID: String? = nil
) -> NativeOfflinePackRecord? {
    safelyReadObjectiveCValue {
        let metadataJSON = String(data: pack.context, encoding: .utf8)
        return NativeOfflinePackRecord(
            nativePackID: resolvedNativePackID(
                metadataJSON: metadataJSON,
                fallbackNativePackID: fallbackNativePackID ?? pack.regionId?.stringValue ?? ""
            ),
            metadataJSON: metadataJSON,
            styleURI: pack.region.styleURL.absoluteString
        )
    }
}

private func safeNativePackID(from pack: MLNOfflinePack) -> String? {
    safelyReadObjectiveCValue {
        resolvedNativePackID(
            metadataJSON: String(data: pack.context, encoding: .utf8),
            fallbackNativePackID: pack.regionId?.stringValue ?? ""
        )
    }
}

private func safePackState(from pack: MLNOfflinePack) -> MLNOfflinePackState? {
    safelyReadObjectiveCValue {
        pack.state
    }
}

private func nativeOfflinePackStatus(from pack: MLNOfflinePack) -> NativeOfflinePackStatus? {
    safelyReadObjectiveCValue {
        nativeOfflinePackStatus(
            completedResourceCount: Int(pack.progress.countOfResourcesCompleted),
            requiredResourceCount: Int(pack.progress.countOfResourcesExpected),
            stateIsComplete: pack.state == .complete
        )
    }
}

private final class ObjectiveCValueBox<T>: NSObject {
    let value: T

    init(_ value: T) {
        self.value = value
    }
}

@discardableResult
private func safelyPerformObjectiveCMessage(_ body: () -> Void) -> Bool {
    var error: NSError?
    return CatchObjCExceptionVoid(body, &error)
}

private func safelyReadObjectiveCValue<T>(_ body: () -> T) -> T? {
    var error: NSError?
    let boxed = CatchObjCExceptionObject({
        ObjectiveCValueBox(body())
    }, &error) as? ObjectiveCValueBox<T>
    return boxed?.value
}

private extension RegionBounds {
    var mapLibreCoordinateBounds: MLNCoordinateBounds {
        MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: south, longitude: west),
            ne: CLLocationCoordinate2D(latitude: north, longitude: east)
        )
    }
}

#else

final class MapLibreNativeOfflinePackManager: NativeOfflinePackManaging {
    func listPacks() async throws -> [NativeOfflinePackRecord] { [] }
    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? { nil }
    func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> { AsyncStream { $0.finish() } }
    func activatePack(nativePackID: String) async {}
    func createPack(_ request: NativeOfflinePackCreateRequest) async throws -> NativeOfflinePackRecord {
        throw NativeOfflinePackManagerError.unsupported
    }
    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {
        throw NativeOfflinePackManagerError.unsupported
    }
    func deletePack(nativePackID: String) async throws {
        throw NativeOfflinePackManagerError.unsupported
    }
}

func resolvedNativePackID(metadataJSON: String?, fallbackNativePackID: String) -> String {
    decodeOfflineRegionMetadata(metadataJSON)?.regionID
        ?? fallbackNativePackID.trimmingCharacters(in: .whitespacesAndNewlines)
}

func nativeOfflinePackStatus(
    completedResourceCount: Int,
    requiredResourceCount: Int,
    stateIsComplete: Bool
) -> NativeOfflinePackStatus {
    NativeOfflinePackStatus(
        completedResourceCount: completedResourceCount,
        requiredResourceCount: requiredResourceCount,
        isComplete: stateIsComplete || (requiredResourceCount > 0 && completedResourceCount >= requiredResourceCount)
    )
}

#endif
