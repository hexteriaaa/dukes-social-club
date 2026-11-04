//
//  Profile.swift
//  Dukes
//
//  Mirrors the `profiles` table. Column names are snake_case in Postgres;
//  the Supabase decoder does NOT convert case, so we map explicitly with CodingKeys.
//

import Foundation

struct Profile: Identifiable, Codable, Hashable {
    let id: UUID
    var firstName: String
    var occupation: String?
    var neighborhood: String?
    var interests: [String]
    var instagram: String?
    var bio: String?
    var photoURL: String?
    var memberNumber: Int?
    var status: String
    var isAdmin: Bool
    var showOccupation: Bool
    var showNeighborhood: Bool
    var showInstagram: Bool
    var createdAt: Date
    /// Set once the member accepts the community guidelines (onboarding gate).
    var acceptedGuidelinesAt: Date?
    /// LEGACY: still written by the Stripe webhook so build 8 (which routed on
    /// it) keeps working, but nothing in this build gates on it any more.
    /// Access comes from `hasMembershipAccess` (0016).
    var membershipActivatedAt: Date?
    /// Status of the member's current Stripe subscription (active, trialing,
    /// past_due, incomplete, unpaid, paused, canceled, incomplete_expired).
    var subscriptionStatus: String?
    /// Permanent complimentary membership — never sees the payment gate (0009).
    var membershipComped: Bool
    /// Free access until this moment, after which the payment gate applies (0009).
    var trialEndsAt: Date?
    /// Club-set joining year shown on profiles; admin-only to change (0013).
    var memberSinceYear: Int?
    /// When a canceled subscription stops: Stripe's cancel_at, or the period
    /// end for a cancel-at-period-end. Written by the Edge Functions (0018).
    var subscriptionCancelAt: Date?
    /// Push notification preferences (0018). Each defaults to on; the member
    /// may write these four columns on their own row.
    var notifyClubNews: Bool
    var notifyReplies: Bool
    var notifyReminders: Bool
    /// Admin alerts (new requests, reports). Only meaningful for admins.
    var notifyAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case firstName = "first_name"
        case occupation
        case neighborhood
        case interests
        case instagram
        case bio
        case photoURL = "photo_url"
        case memberNumber = "member_number"
        case status
        case isAdmin = "is_admin"
        case showOccupation = "show_occupation"
        case showNeighborhood = "show_neighborhood"
        case showInstagram = "show_instagram"
        case createdAt = "created_at"
        case acceptedGuidelinesAt = "accepted_guidelines_at"
        case membershipActivatedAt = "membership_activated_at"
        case subscriptionStatus = "subscription_status"
        case membershipComped = "membership_comped"
        case trialEndsAt = "trial_ends_at"
        case memberSinceYear = "member_since_year"
        case subscriptionCancelAt = "subscription_cancel_at"
        case notifyClubNews = "notify_club_news"
        case notifyReplies = "notify_replies"
        case notifyReminders = "notify_reminders"
        case notifyAdmin = "notify_admin"
    }

    var isApproved: Bool { status == "approved" }
    var hasAcceptedGuidelines: Bool { acceptedGuidelinesAt != nil }

    /// Admins and comped members never pay.
    var hasComplimentaryAccess: Bool { isAdmin || membershipComped }

    /// Currently inside a free trial window.
    var isOnTrial: Bool {
        guard let trialEndsAt else { return false }
        return trialEndsAt > Date()
    }

    // MARK: Membership access
    //
    // Mirrors the server's access rule exactly — has_active_membership() in
    // 0016 and the create-subscription / stripe-webhook Edge Functions. Change
    // all of them together. (Approval and accepted guidelines are checked
    // separately, by SessionViewModel's routing.)

    /// Stripe statuses that grant access. past_due is deliberately included:
    /// it means Stripe is still retrying the card (dunning). Access ends when
    /// Stripe finally moves the subscription to canceled or unpaid.
    static let accessSubscriptionStatuses: Set<String> = ["active", "trialing", "past_due"]

    /// Stripe statuses where the subscription still exists and could charge the
    /// card: the access statuses, a first payment still pending (incomplete),
    /// and open-but-no-access (unpaid, paused).
    static let liveSubscriptionStatuses: Set<String> =
        accessSubscriptionStatuses.union(["incomplete", "unpaid", "paused"])

    /// Stripe statuses where a real recurring charge exists: the live statuses
    /// minus incomplete, an unfinished first payment that charged nothing and
    /// simply expires (Stripe makes it incomplete_expired within ~23 hours).
    static let billedSubscriptionStatuses: Set<String> =
        accessSubscriptionStatuses.union(["unpaid", "paused"])

    /// Paying through Stripe right now (including card retries).
    var hasPaidSubscription: Bool {
        guard let subscriptionStatus else { return false }
        return Self.accessSubscriptionStatuses.contains(subscriptionStatus)
    }

    /// May use the club: admin, complimentary, inside a free trial, or paying.
    var hasMembershipAccess: Bool {
        isAdmin || membershipComped || isOnTrial || hasPaidSubscription
    }

    /// Has a Stripe subscription that could still bill them, so they need a
    /// way to manage or cancel it (even if they're complimentary now).
    var hasLiveSubscription: Bool {
        guard let subscriptionStatus else { return false }
        return Self.liveSubscriptionStatuses.contains(subscriptionStatus)
    }

    /// Has a recurring Stripe charge that keeps billing them until it's
    /// canceled — what the "complimentary but still paying" warnings mean.
    /// The portal button uses `hasLiveSubscription` instead.
    var isBeingBilled: Bool {
        guard let subscriptionStatus else { return false }
        return Self.billedSubscriptionStatuses.contains(subscriptionStatus)
    }

    /// New York calendar days until the trial's end day (0 when it ends
    /// today, 1 tomorrow), nil when not on one. Counted on the club's clock so
    /// the pill, the Home banner and the reminder push agree.
    var trialDaysRemaining: Int? {
        guard let trialEndsAt, trialEndsAt > Date() else { return nil }
        return max(0, ClubTime.daysUntil(trialEndsAt))
    }

    /// The Stripe subscription has been canceled but still runs until this
    /// (future) moment, when access ends.
    var pendingCancellationDate: Date? {
        guard hasPaidSubscription, let subscriptionCancelAt, subscriptionCancelAt > Date() else { return nil }
        return subscriptionCancelAt
    }

    /// Member number formatted for display, e.g. "No. 042".
    var formattedMemberNumber: String? {
        guard let memberNumber else { return nil }
        return String(format: "No. %03d", memberNumber)
    }
}

// MARK: - Tolerant decoding

extension Profile {
    // Decoded by hand rather than synthesised so a column the database doesn't
    // have yet (or a future one this build predates) degrades to a default
    // instead of failing the whole profile load. A non-optional field with a
    // missing key throws `keyNotFound`, which surfaces to the member as
    // "The data couldn't be read because it is missing" and locks them out.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        firstName = try c.decodeIfPresent(String.self, forKey: .firstName) ?? ""
        occupation = try c.decodeIfPresent(String.self, forKey: .occupation)
        neighborhood = try c.decodeIfPresent(String.self, forKey: .neighborhood)
        interests = try c.decodeIfPresent([String].self, forKey: .interests) ?? []
        instagram = try c.decodeIfPresent(String.self, forKey: .instagram)
        bio = try c.decodeIfPresent(String.self, forKey: .bio)
        photoURL = try c.decodeIfPresent(String.self, forKey: .photoURL)
        memberNumber = try c.decodeIfPresent(Int.self, forKey: .memberNumber)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        isAdmin = try c.decodeIfPresent(Bool.self, forKey: .isAdmin) ?? false
        showOccupation = try c.decodeIfPresent(Bool.self, forKey: .showOccupation) ?? false
        showNeighborhood = try c.decodeIfPresent(Bool.self, forKey: .showNeighborhood) ?? false
        showInstagram = try c.decodeIfPresent(Bool.self, forKey: .showInstagram) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        acceptedGuidelinesAt = try c.decodeIfPresent(Date.self, forKey: .acceptedGuidelinesAt)
        // Legacy (see the property) — still decoded, never gated on.
        membershipActivatedAt = try c.decodeIfPresent(Date.self, forKey: .membershipActivatedAt)
        subscriptionStatus = try c.decodeIfPresent(String.self, forKey: .subscriptionStatus)
        // Added by migration 0009 — absent on databases that predate it.
        membershipComped = try c.decodeIfPresent(Bool.self, forKey: .membershipComped) ?? false
        trialEndsAt = try c.decodeIfPresent(Date.self, forKey: .trialEndsAt)
        memberSinceYear = try c.decodeIfPresent(Int.self, forKey: .memberSinceYear)
        // Added by migration 0018 — absent on databases that predate it.
        subscriptionCancelAt = try c.decodeIfPresent(Date.self, forKey: .subscriptionCancelAt)
        notifyClubNews = try c.decodeIfPresent(Bool.self, forKey: .notifyClubNews) ?? true
        notifyReplies = try c.decodeIfPresent(Bool.self, forKey: .notifyReplies) ?? true
        notifyReminders = try c.decodeIfPresent(Bool.self, forKey: .notifyReminders) ?? true
        notifyAdmin = try c.decodeIfPresent(Bool.self, forKey: .notifyAdmin) ?? true
    }
}

// MARK: - Notification preferences

/// One of the member's push notification switches (the `notify_*` columns).
enum NotificationPreference: String, CaseIterable, Identifiable {
    case clubNews = "notify_club_news"
    case replies = "notify_replies"
    case reminders = "notify_reminders"
    case admin = "notify_admin"

    var id: String { rawValue }

    /// The profiles column this switch writes.
    var column: String { rawValue }

    var title: String {
        switch self {
        case .clubNews: return "Club news"
        case .replies: return "Replies to my posts"
        case .reminders: return "Reminders"
        case .admin: return "Admin alerts"
        }
    }

    var detail: String {
        switch self {
        case .clubNews: return "New events, announcements and feed posts"
        case .replies: return "When a member replies to something you posted"
        case .reminders: return "Events you're going to, waitlist spots, and your free trial"
        case .admin: return "New membership requests and reports"
        }
    }

    func isOn(in profile: Profile) -> Bool {
        switch self {
        case .clubNews: return profile.notifyClubNews
        case .replies: return profile.notifyReplies
        case .reminders: return profile.notifyReminders
        case .admin: return profile.notifyAdmin
        }
    }
}

/// Payload for updating the fields a member is allowed to edit.
/// Privileged columns (status, member_number, is_admin) are intentionally omitted
/// and are additionally protected by a database trigger.
struct ProfileUpdate: Encodable {
    var firstName: String
    var occupation: String
    var neighborhood: String
    var instagram: String
    var bio: String
    var interests: [String]
    /// Only sent when present so we never clobber an existing photo by accident.
    var photoURL: String?
    var showOccupation: Bool
    var showNeighborhood: Bool
    var showInstagram: Bool

    enum CodingKeys: String, CodingKey {
        case firstName = "first_name"
        case occupation
        case neighborhood
        case instagram
        case bio
        case interests
        case photoURL = "photo_url"
        case showOccupation = "show_occupation"
        case showNeighborhood = "show_neighborhood"
        case showInstagram = "show_instagram"
    }
}

#if DEBUG
extension Profile {
    static let preview = Profile(
        id: UUID(),
        firstName: "Alexander",
        occupation: "Architect",
        neighborhood: "West Village",
        interests: ["Design", "Natural wine", "Jazz"],
        instagram: "alex.o",
        bio: "Building quiet, considered spaces around the city.",
        photoURL: nil,
        memberNumber: 42,
        status: "approved",
        isAdmin: false,
        showOccupation: true,
        showNeighborhood: true,
        showInstagram: true,
        createdAt: Date(),
        acceptedGuidelinesAt: Date(),
        membershipActivatedAt: Date(),
        subscriptionStatus: "active",
        membershipComped: false,
        trialEndsAt: nil,
        memberSinceYear: nil,
        subscriptionCancelAt: nil,
        notifyClubNews: true,
        notifyReplies: true,
        notifyReminders: true,
        notifyAdmin: true
    )
}
#endif
