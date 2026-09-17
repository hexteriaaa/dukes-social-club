//
//  AnnouncementService.swift
//  Dukes
//
//  Admin management of club announcements. Members read the latest ones
//  pinned above the feed on Home (see HomeService).
//

import Foundation
import Supabase

@MainActor
final class AnnouncementService {
    static let shared = AnnouncementService()

    private let client = SupabaseManager.shared
    private init() {}

    /// Every announcement, newest first.
    func fetchAll() async throws -> [Announcement] {
        try await client
            .from("announcements")
            .select()
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    func create(_ input: AnnouncementInput) async throws {
        try await client
            .from("announcements")
            .insert(input)
            .execute()
    }

    func update(id: UUID, _ input: AnnouncementInput) async throws {
        try await client
            .from("announcements")
            .update(input)
            .eq("id", value: id)
            .execute()
    }

    func delete(id: UUID) async throws {
        try await client
            .from("announcements")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}
