//
//  PushService.swift
//  Dukes
//
//  Push notifications on this phone: the system permission, the APNs device
//  token, and registering that token for the signed-in member with
//  `register_device` (0018). The server decides what to send and to whom;
//  the member's on/off switches live on their profile (the notify_* columns).
//
//  Permission is only ever requested from a soft prompt the member taps (the
//  pending screen's "Notify me when I'm approved", the Home card, My Profile →
//  Notifications), never cold at launch. Nothing here blocks the UI:
//  registration runs in the background and a failure is simply retried on
//  the next launch, sign-in or profile reload.
//

import Foundation
import Observation
import Supabase
import UIKit
import UserNotifications

@MainActor
@Observable
final class PushService {
    static let shared = PushService()

    /// The system permission; `.notDetermined` until the member answers a
    /// soft prompt.
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    /// False until the permission has been read once, so a soft prompt
    /// doesn't flash up before the status is known.
    private(set) var hasLoadedStatus = false

    @ObservationIgnored private let client = SupabaseManager.shared
    /// This phone's APNs token (hex), once iOS hands it over.
    @ObservationIgnored private var deviceToken: String?
    /// The token and member the server last confirmed (this app run), and
    /// a registration in flight — so frequent calls rarely hit the server.
    @ObservationIgnored private var registered: Registration?
    @ObservationIgnored private var registering: Registration?

    private struct Registration: Equatable {
        let token: String
        let userID: UUID
    }

    private init() {}

    /// Which APNs environment issued the token. Builds run from Xcode are
    /// signed for the sandbox; TestFlight and the App Store for production.
    private static var environment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    /// Notifications are allowed (fully, provisionally, or for an App Clip).
    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    /// The member turned notifications off for Dukes in Settings.
    var isDenied: Bool { hasLoadedStatus && authorizationStatus == .denied }

    /// The system hasn't asked yet, so a soft prompt can.
    var canAsk: Bool { hasLoadedStatus && authorizationStatus == .notDetermined }

    // MARK: Lifecycle

    /// At launch: read the permission and, when notifications are allowed,
    /// ask iOS for the device token (every launch: the token can change).
    func start() {
        Task { await refreshAndRequestToken() }
    }

    /// Back in the foreground: the member may have changed the permission
    /// in Settings.
    func refreshOnForeground() {
        Task { await refreshAndRequestToken() }
    }

    /// A member's session is active (launch, sign-in, profile reload):
    /// make sure this phone is registered to them. Cheap to call often — it
    /// only reaches the server when the token or the member changed.
    func registerDeviceIfNeeded() {
        Task { await registerToken() }
    }

    /// The soft prompt's button: ask the system for permission, and
    /// register this phone if it's granted. Returns whether it was.
    @discardableResult
    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshStatus()
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return granted
    }

    /// iOS delivered this phone's token (AppDelegate).
    func didRegister(deviceToken data: Data) {
        deviceToken = data.map { String(format: "%02x", $0) }.joined()
        Task { await registerToken() }
    }

    /// Detach this phone from the member before signing out (or deleting
    /// the account), while their session can still authorize the call. Capped
    /// at a few seconds so a slow network never holds up signing out; if it
    /// doesn't get through, the next account to register this phone takes
    /// the token over anyway.
    func unregisterDevice() async {
        let token = registered?.token ?? deviceToken
        registered = nil
        guard let token, AuthService.shared.currentUserID != nil else { return }
        let request = Task {
            _ = try await client
                .rpc("unregister_device", params: ["device_token": token])
                .execute()
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(3))
            request.cancel()
        }
        _ = await request.result
        timeout.cancel()
    }

    // MARK: Private

    private func refreshStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
        hasLoadedStatus = true
    }

    private func refreshAndRequestToken() async {
        await refreshStatus()
        guard isAuthorized else { return }
        // iOS answers through AppDelegate → didRegister(deviceToken:).
        UIApplication.shared.registerForRemoteNotifications()
    }

    private func registerToken() async {
        guard let token = deviceToken, let userID = AuthService.shared.currentUserID else { return }
        let wanted = Registration(token: token, userID: userID)
        guard registered != wanted, registering != wanted else { return }
        registering = wanted
        defer { if registering == wanted { registering = nil } }
        do {
            try await client
                .rpc("register_device", params: ["device_token": token, "env": Self.environment])
                .execute()
            registered = wanted
        } catch {
            // Retried on the next launch, sign-in or profile reload.
        }
    }
}
