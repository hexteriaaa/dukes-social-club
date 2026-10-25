//
//  RosterMember.swift
//  Dukes
//
//  One approved member as the admin roster sees them — membership standing
//  plus email — from the admin-only `admin_member_roster()` RPC (0018).
//  Unlike DirectoryMember this includes private billing columns, so it's
//  only ever loaded on the Admin Panel → Members screen.
//

import Foundation
import SwiftUI

struct RosterMember: Identifiable, Decodable, Hashable {
    let id: UUID
    var firstName: String
    var email: String?
    var memberNumber: Int?
    /// The club-set joining year (nil = not set; profiles fall back to the
    /// account's year).
    var memberSinceYear: Int?
    var isAdmin: Bool
    var membershipComped: Bool
    var trialEndsAt: Date?
    var subscriptionStatus: String?
    var subscriptionCancelAt: Date?
    var acceptedGuidelinesAt: Date?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case firstName = "first_name"
        case email
        case memberNumber = "member_number"
        case memberSinceYear = "member_since_year"
        case isAdmin = "is_admin"
        case membershipComped = "membership_comped"
        case trialEndsAt = "trial_ends_at"
        case subscriptionStatus = "subscription_status"
        case subscriptionCancelAt = "subscription_cancel_at"
        case acceptedGuidelinesAt = "accepted_guidelines_at"
        case createdAt = "created_at"
    }

    // MARK: Display

    var displayName: String {
        let trimmed = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dukes Member" : trimmed
    }

    /// "No. 042".
    var formattedMemberNumber: String? {
        guard let memberNumber else { return nil }
        return String(format: "No. %03d", memberNumber)
    }

    var isOnTrial: Bool {
        guard let trialEndsAt else { return false }
        return trialEndsAt > Date()
    }

    // MARK: Standing

    /// Where the member stands, in the order the chip reports it: a paying
    /// member who also has a trial date set is billed now, so Paying wins.
    enum Standing: Hashable {
        case admin
        case complimentary
        case paying
        /// Stripe is retrying their card (past_due); access continues.
        case paymentDue
        case trial(until: Date)
        /// No comp, trial or working subscription: the payment screen.
        case unpaid
    }

    var standing: Standing {
        if isAdmin { return .admin }
        if membershipComped { return .complimentary }
        switch subscriptionStatus {
        case "active", "trialing": return .paying
        case "past_due": return .paymentDue
        default: break
        }
        if let trialEndsAt, trialEndsAt > Date() { return .trial(until: trialEndsAt) }
        return .unpaid
    }

    /// "Admin", "Complimentary", "Trial until Jan 1", "Paying",
    /// "Payment due", "Unpaid".
    var standingText: String {
        switch standing {
        case .admin: return "Admin"
        case .complimentary: return "Complimentary"
        case .paying: return "Paying"
        case .paymentDue: return "Payment due"
        case .trial(let until): return "Trial until \(ClubTime.shortDate(until))"
        case .unpaid: return "Unpaid"
        }
    }

    var standingColor: Color {
        switch standing {
        case .admin: return DukesTheme.accent
        case .complimentary, .trial: return DukesTheme.gold
        case .paying: return DukesTheme.success
        case .paymentDue: return DukesTheme.error
        case .unpaid: return DukesTheme.textTertiary
        }
    }

    /// Free-text match on what the roster shows: name, email, number.
    func matches(_ query: String) -> Bool {
        let haystack = [displayName, email ?? "", formattedMemberNumber ?? "", memberNumber.map(String.init) ?? ""]
        return haystack.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    /// What MemberDetailView shows for a member missing from the directory
    /// (the directory is preferred: it has their photo and profile).
    var directoryFallback: DirectoryMember {
        DirectoryMember(
            id: id,
            firstName: firstName,
            photoURL: nil,
            memberNumber: memberNumber,
            bio: nil,
            interests: [],
            occupation: nil,
            neighborhood: nil,
            instagram: nil,
            createdAt: createdAt,
            memberSinceYear: memberSinceYear
        )
    }
}

// MARK: - Tolerant decoding

extension RosterMember {
    // A missing column degrades to a default instead of failing the roster.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        firstName = try c.decodeIfPresent(String.self, forKey: .firstName) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email)
        memberNumber = try c.decodeIfPresent(Int.self, forKey: .memberNumber)
        memberSinceYear = try c.decodeIfPresent(Int.self, forKey: .memberSinceYear)
        isAdmin = try c.decodeIfPresent(Bool.self, forKey: .isAdmin) ?? false
        membershipComped = try c.decodeIfPresent(Bool.self, forKey: .membershipComped) ?? false
        trialEndsAt = try c.decodeIfPresent(Date.self, forKey: .trialEndsAt)
        subscriptionStatus = try c.decodeIfPresent(String.self, forKey: .subscriptionStatus)
        subscriptionCancelAt = try c.decodeIfPresent(Date.self, forKey: .subscriptionCancelAt)
        acceptedGuidelinesAt = try c.decodeIfPresent(Date.self, forKey: .acceptedGuidelinesAt)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

// MARK: - Filters

/// The roster's filter chips.
enum RosterFilter: String, CaseIterable, Identifiable {
    case all
    case trial
    case paying
    case complimentary
    case unpaid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .trial: return "Trial"
        case .paying: return "Paying"
        case .complimentary: return "Complimentary"
        case .unpaid: return "Unpaid"
        }
    }

    /// Paying includes Payment due (still subscribed, card being retried);
    /// Complimentary includes admins (they never pay either).
    func includes(_ member: RosterMember) -> Bool {
        switch (self, member.standing) {
        case (.all, _): return true
        case (.trial, .trial): return true
        case (.paying, .paying), (.paying, .paymentDue): return true
        case (.complimentary, .complimentary), (.complimentary, .admin): return true
        case (.unpaid, .unpaid): return true
        default: return false
        }
    }
}

#if DEBUG
extension RosterMember {
    static let previewList: [RosterMember] = [
        RosterMember(id: UUID(), firstName: "Auguste", email: "auguste@example.com", memberNumber: 1,
                     memberSinceYear: 2019, isAdmin: true, membershipComped: false, trialEndsAt: nil,
                     subscriptionStatus: nil, subscriptionCancelAt: nil, acceptedGuidelinesAt: Date(),
                     createdAt: Date()),
        RosterMember(id: UUID(), firstName: "Bianca", email: "bianca@example.com", memberNumber: 7,
                     memberSinceYear: nil, isAdmin: false, membershipComped: false,
                     trialEndsAt: ClubTime.startOfNextYear, subscriptionStatus: nil,
                     subscriptionCancelAt: nil, acceptedGuidelinesAt: Date(), createdAt: Date()),
        RosterMember(id: UUID(), firstName: "Marcus", email: "marcus@example.com", memberNumber: 15,
                     memberSinceYear: nil, isAdmin: false, membershipComped: false, trialEndsAt: nil,
                     subscriptionStatus: "active", subscriptionCancelAt: nil, acceptedGuidelinesAt: Date(),
                     createdAt: Date()),
        RosterMember(id: UUID(), firstName: "Sam", email: "sam@example.com", memberNumber: 21,
                     memberSinceYear: nil, isAdmin: false, membershipComped: false, trialEndsAt: nil,
                     subscriptionStatus: "canceled", subscriptionCancelAt: nil, acceptedGuidelinesAt: Date(),
                     createdAt: Date()),
    ]
}
#endif
