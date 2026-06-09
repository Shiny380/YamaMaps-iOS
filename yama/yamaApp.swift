//
//  yamaApp.swift
//  yama
//

import GoogleSignIn
import SwiftUI

@main
struct yamaApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(AppTheme.defaultActiveColor)
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
    }
}
