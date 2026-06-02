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
                .onOpenURL { url in
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
    }
}
