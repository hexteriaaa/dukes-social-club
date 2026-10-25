//
//  NotificationRouter.swift
//  Dukes
//
//  Where a tapped push notification should take the member. The app
//  delegate fills `pending` from the notification's `type` / `id` (the
//  `data` the send-push Edge Function adds next to `aps`); MainTabView
//  switches to the right tab, and that tab opens the screen and clears the
//  request. A request made before the app shows the club (a cold launch, the
//  pending screen) waits here until it can be opened, or is dropped.
//

import Foundation
import Observation

@MainActor
@Observable
final class NotificationRouter {

    enum Destination: Equatable {
        /// Home, at the top of the feed (announcements).
        case home
        /// Events → that event (or just the Events tab without an id).
        case event(UUID?)
        /// Home → that post with its replies.
        case post(UUID)
        /// Admin Panel → Pending Requests.
        case adminRequests
        /// Admin Panel → Reports.
        case adminReports
        /// The membership changed (approved, trial ending): reload the
        /// session, then show My Profile.
        case membership
    }

    /// The destination waiting to be opened, or nil.
    private(set) var pending: Destination?

    /// Bumped when a membership notification arrives while the app is open,
    /// so the session reloads (e.g. the pending screen moves on by itself).
    private(set) var membershipChangeCount = 0

    /// A notification was tapped. Unknown types simply open the app.
    func open(type: String?, id: String?) {
        guard let destination = Self.destination(type: type, id: id) else { return }
        pending = destination
    }

    /// A membership notification arrived in the foreground.
    func membershipDidChange() {
        membershipChangeCount += 1
    }

    /// The screen that handled `pending` (or decided it can't) clears it.
    func clear() {
        pending = nil
    }

    /// Maps the push payload's `type` (and `id`) to a destination.
    static func destination(type: String?, id: String?) -> Destination? {
        let uuid = id.flatMap { UUID(uuidString: $0) }
        switch type {
        case "event": return .event(uuid)
        case "post": return uuid.map { Destination.post($0) } ?? .home
        case "admin_requests": return .adminRequests
        case "admin_reports": return .adminReports
        case "membership": return .membership
        case "home": return .home
        default: return nil
        }
    }
}
