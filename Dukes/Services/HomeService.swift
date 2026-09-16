//
//  HomeService.swift
//  Dukes
//
//  Fetches the small set of "latest" items shown on the Home screen.
//

import Foundation
import Supabase

@MainActor
final class HomeService {
    static let shared = HomeService()

    private let client = SupabaseManager.shared
    private init() {}

    /// The soonest upcoming event (starting now or later).
    func nextEvent() async throws -> Event? {
        let rows: [Event] = try await client
            .from("events")
            .select()
            .gte("starts_at", value: Date())
            .order("starts_at", ascending: true)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// The most recent announcements (Home leads with these).
    func recentAnnouncements(limit: Int = 4) async throws -> [Announcement] {
        try await client
            .from("announcements")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// The most recently added partner location.
    func newestPartner() async throws -> Partner? {
        let rows: [Partner] = try await client
            .from("partners")
            .select()
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first
    }
}
