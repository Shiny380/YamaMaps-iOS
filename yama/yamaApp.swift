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

    var body: some Scene {
        WindowGroup {
            ContentView(
                pendingExternalOpenURL: pendingExternalOpenURL,
                onConsumePendingExternalOpenURL: { pendingExternalOpenURL = nil }
            )
                .tint(AppTheme.defaultActiveColor)
                .environment(\.appActiveColor, AppTheme.defaultActiveColor)
                .onOpenURL { url in
                    guard GIDSignIn.sharedInstance.handle(url) == false else {
                        return
                    }
                    pendingExternalOpenURL = url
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
}
