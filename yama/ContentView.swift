//
//  ContentView.swift
//  yama
//

import SwiftUI

@MainActor
struct ContentView: View {
    @State private var sessionController = AuthSessionController()

    var body: some View {
        AppAuthGateView(sessionController: sessionController)
    }
}

#Preview {
    ContentView()
}
