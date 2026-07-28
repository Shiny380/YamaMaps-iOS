import Foundation
#if canImport(MapLibre)
import CoreLocation
@preconcurrency import MapLibre

final class MapLibreNativeOfflinePackManager: @unchecked Sendable, NativeOfflinePackManaging {
    private let storage: MLNOfflineStorage

    init(storage: MLNOfflineStorage = .shared) {
        self.storage = storage
    }

    func listPacks() async throws -> [NativeOfflinePackRecord] {
        let packs = await loadPacks()
        return packs.map { nativeOfflinePackRecord(from: $0) }
    }

    func status(for nativePackID: String) async throws -> NativeOfflinePackStatus? {
        guard let pack = await pack(for: nativePackID) else {
            return nil
        }
        return await requestStatus(for: pack)
    }

    func progressUpdates(for nativePackID: String) -> AsyncStream<NativeOfflinePackStatus> {
        AsyncStream { continuation in
            let observationBox = OfflinePackObservationBox()
            let task = Task { @MainActor [weak self] in
                guard let self, let pack = await self.pack(for: nativePackID) else {
                    continuation.finish()
                    return
                }

                let yieldCurrentStatus = {
                    _ = continuation.yield(nativeOfflinePackStatus(from: pack))
                }

                observationBox.observations = [
                    pack.observe(\.progress, options: [.new]) { _, _ in
                        yieldCurrentStatus()
                    },
                    pack.observe(\.state, options: [.new]) { _, _ in
                        yieldCurrentStatus()
                    }
                ]

                pack.requestProgress()
                yieldCurrentStatus()
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
                Task { @MainActor in
                    observationBox.invalidate()
                }
            }
        }
    }

    func activatePack(nativePackID: String) async {
        guard let pack = await pack(for: nativePackID) else {
            return
        }
        await MainActor.run {
            pack.resume()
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
        return nativeOfflinePackRecord(from: pack, fallbackNativePackID: request.nativePackID)
    }

    func updateMetadata(nativePackID: String, metadataJSON: String) async throws {
        guard let pack = await pack(for: nativePackID) else {
            throw NativeOfflinePackManagerError.packNotFound
        }
        let metadataData = try metadataData(from: metadataJSON)
        try await updateContext(metadataData, for: pack)
    }

    func deletePack(nativePackID: String) async throws {
        guard let pack = await pack(for: nativePackID) else {
            throw NativeOfflinePackManagerError.packNotFound
        }
        try await remove(pack: pack)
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
    private func pack(for nativePackID: String) async -> MLNOfflinePack? {
        guard let normalizedID = normalizedPackID(nativePackID) else {
            return nil
        }

        let packs = await loadPacks()
        return packs.first { pack in
            resolvedNativePackID(
                metadataJSON: String(data: pack.context, encoding: .utf8),
                fallbackNativePackID: pack.regionId?.stringValue ?? ""
            ) == normalizedID
        }
    }

    @MainActor
    private func loadPacks() async -> [MLNOfflinePack] {
        if let packs = storage.packs {
            return packs
        }

        let holder = KVOObservationHolder()
        return await withCheckedContinuation { continuation in
            var didResume = false
            let finish: () -> Void = {
                guard !didResume else {
                    return
                }
                guard let packs = self.storage.packs else {
                    return
                }
                didResume = true
                holder.invalidate()
                continuation.resume(returning: packs)
            }

            holder.observations = [
                storage.observe(\.packs, options: [.initial, .new]) { _, _ in
                    finish()
                }
            ]
            storage.reloadPacks()
        }
    }

    @MainActor
    private func requestStatus(for pack: MLNOfflinePack) async -> NativeOfflinePackStatus {
        if pack.state != .unknown {
            return nativeOfflinePackStatus(from: pack)
        }

        let holder = KVOObservationHolder()
        return await withCheckedContinuation { continuation in
            var didResume = false
            let finish: () -> Void = {
                guard !didResume else {
                    return
                }
                didResume = true
                holder.invalidate()
                continuation.resume(returning: nativeOfflinePackStatus(from: pack))
            }

            holder.observations = [
                pack.observe(\.progress, options: [.new]) { _, _ in
                    finish()
                },
                pack.observe(\.state, options: [.new]) { _, _ in
                    guard pack.state != .unknown else {
                        return
                    }
                    finish()
                }
            ]

            pack.requestProgress()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                finish()
            }
        }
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

private final class OfflinePackObservationBox {
    var observations: [NSKeyValueObservation] = []

    func invalidate() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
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
) -> NativeOfflinePackRecord {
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

private func nativeOfflinePackStatus(from pack: MLNOfflinePack) -> NativeOfflinePackStatus {
    nativeOfflinePackStatus(
        completedResourceCount: Int(pack.progress.countOfResourcesCompleted),
        requiredResourceCount: Int(pack.progress.countOfResourcesExpected),
        stateIsComplete: pack.state == .complete
    )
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
