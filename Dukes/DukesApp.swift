//
//  DukesApp.swift
//  Dukes
//
//  Created by Alexander Olivier on 7/21/26.
//

import SwiftUI
import StripePaymentSheet

@main
struct DukesApp: App {
    /// Push notification callbacks (device token, foreground banners, taps).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// The single source of auth + routing state, created once for the app's lifetime.
    @State private var session = SessionViewModel()

    init() {
        DukesAppearance.configure()
        STPAPIClient.shared.publishableKey = StripeConfig.publishableKey
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(appDelegate.notificationRouter)
        }
    }
}
