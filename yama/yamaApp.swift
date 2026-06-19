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

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(AppTheme.defaultActiveColor)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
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
