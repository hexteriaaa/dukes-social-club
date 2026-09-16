//
//  ReportService.swift
//  Dukes
//
//  Files content reports and (for admins) reviews them.
//

import Foundation
import Supabase

@MainActor
final class ReportService {
    static let shared = ReportService()

    private let client = SupabaseManager.shared
    private init() {}

    func submit(_ input: ReportInput) async throws {
        try await client
            .from("reports")
            .insert(input)
            .execute()
    }

    // MARK: Admin

    func fetchReports() async throws -> [Report] {
        try await client
            .from("reports")
            .select()
            .order("resolved", ascending: true)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    func setResolved(id: UUID, resolved: Bool) async throws {
        try await client
            .from("reports")
            .update(["resolved": resolved])
            .eq("id", value: id)
            .execute()
    }
}
