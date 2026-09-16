//
//  HomeService.swift
//  Dukes
//
//  Fetches the announcements pinned at the top of Home.
//

import Foundation
import Supabase

@MainActor
final class HomeService {
    static let shared = HomeService()

    private let client = SupabaseManager.shared
    private init() {}

    /// The most recent announcements, newest first.
    func recentAnnouncements(limit: Int = 4) async throws -> [Announcement] {
        try await client
            .from("announcements")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }
}
