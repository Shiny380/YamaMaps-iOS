//
//  yamaApp.swift
//  yama
//

import GoogleSignIn
import SwiftUI

@main
struct yamaApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var recordingLifecycleHost = RecordingRuntimeLifecycleHost()
    @State private var pendingExternalOpenURL: URL?
    @State private var pendingGeoJSONShareLink = PendingGeoJSONShareLinkStore().load()
    @State private var showsInvalidShareLinkNotice = false
    private let pendingGeoJSONShareLinkStore = PendingGeoJSONShareLinkStore()

    var body: some Scene {
        WindowGroup {
            ContentView(
                pendingExternalOpenURL: pendingExternalOpenURL,
                onConsumePendingExternalOpenURL: { pendingExternalOpenURL = nil },
                pendingGeoJSONShareLink: pendingGeoJSONShareLink,
                onConsumePendingGeoJSONShareLink: { link in
                    guard pendingGeoJSONShareLink == link else { return }
                    pendingGeoJSONShareLinkStore.clear()
                    pendingGeoJSONShareLink = nil
                }
            )
                .tint(AppTheme.defaultActiveColor)
                .environment(\.appActiveColor, AppTheme.defaultActiveColor)
                .onOpenURL { url in
                    guard GIDSignIn.sharedInstance.handle(url) == false else {
                        return
                    }
                    guard !handleGeoJSONShareURL(url) else {
                        return
                    }
                    pendingExternalOpenURL = url
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    guard let url = activity.webpageURL else { return }
                    _ = handleGeoJSONShareURL(url)
                }
                .alert("Invalid share link", isPresented: $showsInvalidShareLinkNotice) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Invalid share link.")
                }
                .task {
                    await recordingLifecycleHost.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    Task {
                        await recordingLifecycleHost.handleScenePhase(phase)
                    }
                }
        }
    }

    @discardableResult
    private func handleGeoJSONShareURL(_ url: URL) -> Bool {
        guard GeoJSONShareLinkRouting.isShareRoute(url) else {
            return false
        }
        guard let link = GeoJSONShareLinkRouting.parse(url) else {
            pendingGeoJSONShareLinkStore.clear()
            pendingGeoJSONShareLink = nil
            showsInvalidShareLinkNotice = true
            return true
        }
        pendingGeoJSONShareLinkStore.save(link)
        pendingGeoJSONShareLink = link
        return true
    }
}
