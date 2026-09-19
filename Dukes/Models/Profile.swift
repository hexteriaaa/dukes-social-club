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
    /// Set once the member's membership is active (placeholder until Stripe).
    var membershipActivatedAt: Date?
    /// Stripe subscription state (active, trialing, past_due, canceled…).
    var subscriptionStatus: String?
    /// Permanent complimentary membership — never sees the payment gate (0009).
    var membershipComped: Bool
    /// Free access until this moment, after which the payment gate applies (0009).
    var trialEndsAt: Date?
    /// Club-set joining year shown on profiles; admin-only to change (0013).
    var memberSinceYear: Int?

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
    }

    var isApproved: Bool { status == "approved" }
    var hasAcceptedGuidelines: Bool { acceptedGuidelinesAt != nil }
    var hasActiveMembership: Bool { membershipActivatedAt != nil }

    /// Admins and comped members never pay.
    var hasComplimentaryAccess: Bool { isAdmin || membershipComped }

    /// Currently inside a free trial window.
    var isOnTrial: Bool {
        guard let trialEndsAt else { return false }
        return trialEndsAt > Date()
    }

    /// Whole days left in the trial (0 when it ends today), nil when not on one.
    var trialDaysRemaining: Int? {
        guard let trialEndsAt, trialEndsAt > Date() else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: trialEndsAt).day ?? 0
        return max(0, days)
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
        membershipActivatedAt = try c.decodeIfPresent(Date.self, forKey: .membershipActivatedAt)
        subscriptionStatus = try c.decodeIfPresent(String.self, forKey: .subscriptionStatus)
        // Added by migration 0009 — absent on databases that predate it.
        membershipComped = try c.decodeIfPresent(Bool.self, forKey: .membershipComped) ?? false
        trialEndsAt = try c.decodeIfPresent(Date.self, forKey: .trialEndsAt)
        memberSinceYear = try c.decodeIfPresent(Int.self, forKey: .memberSinceYear)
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
        memberSinceYear: nil
    )
}
#endif
