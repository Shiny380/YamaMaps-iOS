import Foundation
import Network
import Observation

/// Notices are read locally first; acknowledgements are synchronised whenever
/// the authenticated session and connectivity are available.
@MainActor
@Observable
final class AnnouncementCoordinator {
    private let userID: String
    private let installedBuild: Int
    private let store: AnnouncementLocalStore
    private let remote: any AnnouncementRemote
    private let now: () -> Date
    private let monitorNetwork: Bool

    @ObservationIgnored private var connectivity: AnnouncementConnectivityMonitor?
    @ObservationIgnored private var cached = AnnouncementCacheState()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var cacheLoaded = false
    @ObservationIgnored private var sessionReady = false
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var dismissedForSession = false

    private(set) var currentAnnouncement: Announcement?
    private(set) var hasNext = false
    private(set) var isAcknowledging = false
    private(set) var acknowledgementError: String?
    private(set) var hasCompletedStartupCheck = false

    var canStartTutorials: Bool {
        hasCompletedStartupCheck && currentAnnouncement == nil
    }

    init(
        userID: String,
        installedBuild: Int = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0,
        store: AnnouncementLocalStore = .shared,
        remote: (any AnnouncementRemote)? = nil,
        monitorNetwork: Bool = true,
        now: @escaping () -> Date = { Date() }
    ) {
        self.userID = userID
        self.installedBuild = installedBuild
        self.store = store
        self.remote = remote ?? SupabaseAnnouncementRemote(userID: userID)
        self.monitorNetwork = monitorNetwork
        self.now = now
    }

    func start(sessionReady: Bool) async {
        if started {
            // SwiftUI can remove and reattach the shell without recreating
            // its @State coordinator. Restore session/ack monitoring, but do
            // not treat reappearance as a new announcement discovery trigger.
            self.sessionReady = sessionReady
            startConnectivityMonitorIfNeeded()
            await synchronisePending()
            return
        }
        started = true
        self.sessionReady = sessionReady

        do {
            acceptCacheSnapshot(try await store.read(userID: userID))
            cacheLoaded = true
        } catch {
            // Do not replace inaccessible persisted state with a blank cursor.
            hasCompletedStartupCheck = true
            return
        }

        startConnectivityMonitorIfNeeded()

        if self.sessionReady { await refresh() }
        hasCompletedStartupCheck = true
    }

    private func startConnectivityMonitorIfNeeded() {
        guard monitorNetwork && connectivity == nil && cacheLoaded else { return }
        connectivity = AnnouncementConnectivityMonitor { [weak self] in
            Task { @MainActor [weak self] in
                await self?.synchronisePending()
            }
        }
    }

    func updateSessionReady(_ ready: Bool) async {
        sessionReady = ready
        // Session recovery may upload queued receipts, but must not discover
        // new announcements outside launch or a manual Regions refresh.
        if ready {
            await synchronisePending()
        }
    }

    /// A user-initiated Regions pull-to-refresh is the only post-launch
    /// trigger for checking whether new announcements have been published.
    func refreshOnRegionsPull() async {
        await refresh()
    }

    /// Foregrounding does not check for new announcements; it only uploads
    /// acknowledgements already committed to the local offline queue.
    func retryPendingAcknowledgementsOnForeground() async {
        await synchronisePending()
    }

    func stopMonitoring() {
        sessionReady = false
        connectivity?.stop()
        connectivity = nil
    }

    func dismiss() {
        guard !isAcknowledging else { return }
        dismissedForSession = true
        currentAnnouncement = nil
        hasNext = false
        acknowledgementError = nil
    }

    func acknowledgeCurrent() async {
        guard !isAcknowledging, let item = currentAnnouncement else { return }
        isAcknowledging = true
        acknowledgementError = nil
        defer { isAcknowledging = false }

        do {
            // Atomic local persistence is the commit point. Never wait for the RPC.
            acceptCacheSnapshot(try await store.update(userID: userID) {
                $0.recordAcknowledgement(item.id)
            })
            Task { await synchronisePending() }
        } catch {
            acknowledgementError = "Unable to save this announcement as read. Try again."
        }
    }

    func synchronisePending() async {
        guard cacheLoaded && sessionReady && !isSyncing,
              !cached.pendingAcknowledgements.isEmpty else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            let serverCursor = try await remote.readCursor()
            acceptCacheSnapshot(try await store.update(userID: userID) {
                $0.confirmServerCursor(serverCursor)
            })

            // Re-read after every request: the user may acknowledge another
            // announcement while an earlier RPC is in flight.
            while let id = cached.pendingAcknowledgements.first {
                let confirmed = try await remote.acknowledge(id)
                acceptCacheSnapshot(try await store.update(userID: userID) {
                    $0.confirmServerCursor(confirmed)
                })
            }
        } catch {
            // Preserve durable receipts for foreground, sign-in, or
            // connectivity-driven acknowledgement-only retries.
        }
    }

    private func refresh() async {
        guard cacheLoaded && sessionReady && !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            publish()
        }

        await synchronisePending()

        do {
            let serverCursor = try await remote.readCursor()
            acceptCacheSnapshot(try await store.update(userID: userID) {
                $0.confirmServerCursor(serverCursor)
            })

            // This scan cursor is NOT the acknowledgement cursor.
            // It advances by the last fetched ID, including filtered entries.
            let scanStart = max(serverCursor, cached.acknowledgedThrough)
            var scanCursor = scanStart
            var fetched: [Announcement] = []
            while true {
                let page = try await remote.fetchAnnouncements(after: scanCursor, limit: 20)
                guard !page.isEmpty else { break }
                // Only consume up through the first incompatible row.
                let blockedIndex = page.firstIndex { item in
                    !item.isExpired(at: now()) &&
                        ((item.minimumIOSBuild ?? 0) > installedBuild || !item.isSupportedMarkdown)
                }
                let consumed = blockedIndex.map { Array(page.prefix($0 + 1)) } ?? page
                fetched.append(contentsOf: consumed)
                // Persist each page for offline recovery, but don't update
                // the sheet's Next/Done state until the scan completes.
                acceptCacheSnapshot(try await store.update(userID: userID) {
                    $0.merge(consumed)
                }, publishChanges: false)
                scanCursor = page[page.count - 1].id

                if blockedIndex != nil || page.count < 20 { break }
            }
            // A complete scan is authoritative for still-unread notices:
            // stale cached blocked rows may have been deactivated remotely.
            // Capture an immutable snapshot for the @Sendable store closure.
            let fetchedSnapshot = fetched
            acceptCacheSnapshot(try await store.update(userID: userID) {
                $0.reconcileUnread(after: scanStart, with: fetchedSnapshot)
            }, publishChanges: false)
        } catch {
            // Continue displaying cached announcements when offline.
        }
    }

    private func acceptCacheSnapshot(
        _ updated: AnnouncementCacheState,
        publishChanges: Bool = true
    ) {
        // Awaited actor calls can resume out of order on MainActor. Never
        // regress the UI to a snapshot predating a later local acknowledgement.
        guard shouldAcceptCacheSnapshot(current: cached, incoming: updated) else { return }
        cached = updated
        if publishChanges {
            publish()
        }
    }

    private func publish() {
        guard !dismissedForSession else { return }
        let queue = pendingMarkdownAnnouncements(
            state: cached,
            installedBuild: installedBuild,
            now: now()
        )
        let currentID = currentAnnouncement?.id
        currentAnnouncement = queue.first(where: { $0.id == currentID }) ?? queue.first
        hasNext = currentAnnouncement.map { item in
            queue.contains(where: { $0.id > item.id })
        } ?? false
    }
}

/// Only retries unsent acknowledgements; never fetches new announcements.
/// The queue survives force-quit and syncs at the next eligible opportunity.
private final class AnnouncementConnectivityMonitor {
    private let monitor = NWPathMonitor()

    init(onConnected: @escaping @Sendable () -> Void) {
        monitor.pathUpdateHandler = { path in
            if path.status == .satisfied { onConnected() }
        }
        monitor.start(queue: DispatchQueue(label: "com.yamamaps.announcements.connectivity"))
    }

    func stop() {
        monitor.cancel()
    }

    deinit {
        monitor.cancel()
    }
}
