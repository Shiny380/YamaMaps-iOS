//
//  ContentView.swift
//  yama
//

import SwiftUI

@MainActor
struct ContentView: View {
    @State private var sessionController = AuthSessionController()
    let pendingExternalOpenURL: URL?
    let onConsumePendingExternalOpenURL: () -> Void

    init(
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {}
    ) {
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
    }

    var body: some View {
        AppAuthGateView(
            sessionController: sessionController,
            pendingExternalOpenURL: pendingExternalOpenURL,
            onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL
        )
    }
}

#Preview {
    ContentView()
}
