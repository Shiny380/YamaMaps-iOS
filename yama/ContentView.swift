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
    let pendingGeoJSONShareLink: PendingGeoJSONShareLink?
    let onConsumePendingGeoJSONShareLink: (PendingGeoJSONShareLink) -> Void

    init(
        pendingExternalOpenURL: URL? = nil,
        onConsumePendingExternalOpenURL: @escaping () -> Void = {},
        pendingGeoJSONShareLink: PendingGeoJSONShareLink? = nil,
        onConsumePendingGeoJSONShareLink: @escaping (PendingGeoJSONShareLink) -> Void = { _ in }
    ) {
        self.pendingExternalOpenURL = pendingExternalOpenURL
        self.onConsumePendingExternalOpenURL = onConsumePendingExternalOpenURL
        self.pendingGeoJSONShareLink = pendingGeoJSONShareLink
        self.onConsumePendingGeoJSONShareLink = onConsumePendingGeoJSONShareLink
    }

    var body: some View {
        AppAuthGateView(
            sessionController: sessionController,
            pendingExternalOpenURL: pendingExternalOpenURL,
            onConsumePendingExternalOpenURL: onConsumePendingExternalOpenURL,
            pendingGeoJSONShareLink: pendingGeoJSONShareLink,
            onConsumePendingGeoJSONShareLink: onConsumePendingGeoJSONShareLink
        )
    }
}

#Preview {
    ContentView()
}
