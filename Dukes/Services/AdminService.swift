//
//  AdminService.swift
//  Dukes
//
//  Admin-only operations: list pending applicants and approve / deny them,
//  manage members' numbers, joining years and free trials, read the member
//  roster, and remove a member. Everything goes through SECURITY DEFINER RPCs
//  (see migrations 0002, 0009, 0013, 0018) or the admin-remove-member Edge
//  Function; the app never updates another member's row directly.
//

import Foundation
import Supabase

/// How an applicant joins, as `approve_applicant` spells it (0018).
enum ApprovalMembership: String, CaseIterable, Identifiable {
    /// Pays through Stripe after accepting the guidelines.
    case paid
    /// Free until a chosen day, then pays.
    case trial
    /// Complimentary: never charged.
    case comp

    var id: String { rawValue }

    /// Segmented-control label.
    var label: String {
        switch self {
        case .paid: return "Pays"
        case .trial: return "Free trial"
        case .comp: return "Complimentary"
        }
    }
}

@MainActor
final class AdminService {
    static let shared = AdminService()

    private let client = SupabaseManager.shared
    private init() {}

    /// All members awaiting a decision (with email), oldest request first.
    /// Uses an admin-only RPC so applicant emails aren't exposed elsewhere.
    func fetchPendingApplicants() async throws -> [PendingApplicant] {
        try await client
            .rpc("pending_applicants")
            .execute()
            .value
    }

    /// The next free member number, without using it up (0018), to pre-fill
    /// the approval sheet. nil if the server has none to suggest.
    func suggestMemberNumber() async throws -> Int? {
        try await client
            .rpc("suggest_member_number")
            .execute()
            .value
    }

    /// Approve a pending (or previously denied) applicant with their
    /// membership terms, member number and joining year (0018). Returns the
    /// member number they were given. `trialEnd` (a New York calendar day,
    /// after today) is required for `.trial`; a nil `memberNumber` takes the
    /// next free one; a nil `sinceYear` leaves the year unset.
    @discardableResult
    func approveApplicant(
        _ id: UUID,
        membership: ApprovalMembership,
        trialEnd: Date?,
        memberNumber: Int?,
        sinceYear: Int?
    ) async throws -> Int? {
        try await client
            .rpc("approve_applicant", params: ApproveApplicantParams(
                target: id.uuidString,
                membership: membership.rawValue,
                trialEnd: trialEnd.map { ClubTime.dayString($0) },
                newNumber: memberNumber,
                sinceYear: sinceYear
            ))
            .execute()
            .value
    }

    /// Change the membership terms of an already-approved member.
    /// `trialDays` of 0 clears an existing trial; nil leaves it untouched.
    func setMembershipTerms(_ id: UUID, comped: Bool? = nil, trialDays: Int? = nil) async throws {
        try await client
            .rpc("set_membership_terms", params: TermsParams(
                target: id.uuidString, comp: comped, trialDays: trialDays
            ))
            .execute()
    }

    /// Set (or clear, with nil) the joining year shown on a member's profile.
    /// Admin-only, enforced by the RPC (0013).
    func setMemberSinceYear(_ id: UUID, year: Int?) async throws {
        try await client
            .rpc("set_member_since_year", params: MemberSinceParams(target: id.uuidString, yearValue: year))
            .execute()
    }

    /// Give a member a specific number (1–99999). The RPC refuses a number
    /// another member has, with a message like "No. 012 already belongs to
    /// Sam." (0018).
    func setMemberNumber(_ id: UUID, number: Int) async throws {
        try await client
            .rpc("set_member_number", params: MemberNumberParams(target: id.uuidString, newNumber: number))
            .execute()
    }

    /// Set the free-trial end day (New York) for approved members, or end
    /// their trials now with `trialEnd` nil (0018). Returns how many members
    /// were updated.
    @discardableResult
    func setTrialEnd(_ ids: [UUID], trialEnd: Date?) async throws -> Int {
        let updated: Int? = try await client
            .rpc("set_trial_end", params: TrialEndParams(
                targets: ids.map(\.uuidString),
                trialEnd: trialEnd.map { ClubTime.dayString($0) }
            ))
            .execute()
            .value
        return updated ?? 0
    }

    /// Every approved member with their membership standing and email, in
    /// member-number order (0018).
    func fetchMemberRoster() async throws -> [RosterMember] {
        try await client
            .rpc("admin_member_roster")
            .execute()
            .value
    }

    /// End a member's membership (not their account): the
    /// `admin-remove-member` Edge Function cancels their Stripe billing, then
    /// sets them to rejected without comp or trial. Admins can't be removed.
    func removeMember(_ id: UUID) async throws {
        try await client.functions.invoke(
            "admin-remove-member",
            options: FunctionInvokeOptions(method: .post, body: RemoveMemberBody(memberId: id.uuidString))
        )
    }

    func deny(_ id: UUID) async throws {
        try await client
            .rpc("deny_member", params: ["target": id.uuidString])
            .execute()
    }

    // MARK: Parameters

    private struct MemberSinceParams: Encodable {
        let target: String
        let yearValue: Int?

        enum CodingKeys: String, CodingKey {
            case target
            case yearValue = "year_value"
        }

        // Encode nil as an explicit null so the year can be cleared.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(target, forKey: .target)
            try c.encode(yearValue, forKey: .yearValue)
        }
    }

    private struct ApproveApplicantParams: Encodable {
        let target: String
        let membership: String
        let trialEnd: String?
        let newNumber: Int?
        let sinceYear: Int?

        enum CodingKeys: String, CodingKey {
            case target, membership
            case trialEnd = "trial_end"
            case newNumber = "new_number"
            case sinceYear = "since_year"
        }

        // Every argument is sent, nulls included, so PostgREST always picks
        // the five-argument function.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(target, forKey: .target)
            try c.encode(membership, forKey: .membership)
            try c.encode(trialEnd, forKey: .trialEnd)
            try c.encode(newNumber, forKey: .newNumber)
            try c.encode(sinceYear, forKey: .sinceYear)
        }
    }

    private struct MemberNumberParams: Encodable {
        let target: String
        let newNumber: Int

        enum CodingKeys: String, CodingKey {
            case target
            case newNumber = "new_number"
        }
    }

    private struct TrialEndParams: Encodable {
        let targets: [String]
        let trialEnd: String?

        enum CodingKeys: String, CodingKey {
            case targets
            case trialEnd = "trial_end"
        }

        // nil is sent as an explicit null: "end their trials now".
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(targets, forKey: .targets)
            try c.encode(trialEnd, forKey: .trialEnd)
        }
    }

    private struct TermsParams: Encodable {
        let target: String
        let comp: Bool?
        let trialDays: Int?

        enum CodingKeys: String, CodingKey {
            case target, comp
            case trialDays = "trial_days"
        }
    }

    private struct RemoveMemberBody: Encodable {
        let memberId: String

        // The Edge Function reads camelCase JSON (like the other functions).
        enum CodingKeys: String, CodingKey {
            case memberId
        }
    }
}
