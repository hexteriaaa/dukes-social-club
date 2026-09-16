//
//  PartnerService.swift
//  Dukes
//
//  Reads the partner perks catalogue.
//

import Foundation
import Supabase

@MainActor
final class PartnerService {
    static let shared = PartnerService()

    private let client = SupabaseManager.shared
    private init() {}

    func fetchPartners() async throws -> [Partner] {
        try await client
            .from("partners")
            .select()
            .order("category", ascending: true)
            .order("name", ascending: true)
            .execute()
            .value
    }

    // MARK: Admin CRUD (RLS restricts these to admins)

    @discardableResult
    func createPartner(_ input: PartnerInput) async throws -> Partner {
        try await client
            .from("partners")
            .insert(input)
            .select()
            .single()
            .execute()
            .value
    }

    @discardableResult
    func updatePartner(id: UUID, _ input: PartnerInput) async throws -> Partner {
        try await client
            .from("partners")
            .update(input)
            .eq("id", value: id)
            .select()
            .single()
            .execute()
            .value
    }

    func deletePartner(id: UUID) async throws {
        try await client
            .from("partners")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}
