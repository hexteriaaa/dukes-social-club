//
//  AppDelegate.swift
//  Dukes
//
//  The UIKit hooks SwiftUI doesn't offer, attached with
//  UIApplicationDelegateAdaptor: the APNs device-token callbacks, and the
//  notification center delegate that shows banners while the app is open and
//  routes a tapped notification (NotificationRouter).
//

import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    /// Where a tapped notification wants to go. DukesApp puts it in the
    /// SwiftUI environment.
    let notificationRouter = NotificationRouter()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Set before launch finishes, or the tap that launched the app is lost.
        UNUserNotificationCenter.current().delegate = self
        PushService.shared.start()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushService.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // No APNs (no network, a simulator without push): retried on the next
        // launch. Never surfaced to the member.
    }

    // MARK: UNUserNotificationCenterDelegate
    //
    // The system calls these on a queue of its choosing, so they're
    // nonisolated and hand the payload's plain strings to the main actor.

    /// Show the banner even while the app is open. A membership change
    /// (e.g. "You're in") also reloads the session, so the pending screen
    /// moves on by itself.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let type = notification.request.content.userInfo["type"] as? String
        completionHandler([.banner, .list, .sound])
        guard type == "membership" else { return }
        Task { @MainActor in
            self.notificationRouter.membershipDidChange()
        }
    }

    /// A tapped notification: open what it's about.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let type = userInfo["type"] as? String
        let id = userInfo["id"] as? String
        completionHandler()
        Task { @MainActor in
            self.notificationRouter.open(type: type, id: id)
        }
    }
}
