//
//  AdminService.swift
//  Dukes
//
//  Admin-only operations: list pending applicants and approve / deny them.
//  The approve/deny calls go through SECURITY DEFINER RPCs (see migration 0002);
//  the app never updates another member's status directly.
//

import Foundation
import Supabase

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

    /// Approve an applicant, optionally comping them for life or starting a
    /// free trial of `trialDays` days (see migration 0009).
    func approve(_ id: UUID, comped: Bool = false, trialDays: Int? = nil) async throws {
        try await client
            .rpc("approve_member", params: ApproveParams(
                target: id.uuidString, comp: comped, trialDays: trialDays
            ))
            .execute()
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

    private struct ApproveParams: Encodable {
        let target: String
        let comp: Bool
        let trialDays: Int?

        enum CodingKeys: String, CodingKey {
            case target, comp
            case trialDays = "trial_days"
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

    func deny(_ id: UUID) async throws {
        try await client
            .rpc("deny_member", params: ["target": id.uuidString])
            .execute()
    }
}
