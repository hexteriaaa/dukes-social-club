//
//  ProfileService.swift
//  Dukes
//
//  Reads and writes rows in the `profiles` table.
//

import Foundation
import Supabase

@MainActor
final class ProfileService {
    static let shared = ProfileService()

    private let client = SupabaseManager.shared
    private init() {}

    /// Fetch a single profile by id (typically the signed-in user's own row).
    func fetchProfile(id: UUID) async throws -> Profile {
        try await client
            .from("profiles")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value
    }

    /// Apply an edit to the member's own profile and return the updated row.
    func updateProfile(_ update: ProfileUpdate, id: UUID) async throws -> Profile {
        try await client
            .from("profiles")
            .update(update)
            .eq("id", value: id)
            .select()
            .single()
            .execute()
            .value
    }

    /// Turn one push notification preference on or off and return the
    /// updated row. Members may write only these `notify_*` columns of their
    /// own row besides the profile fields (0018).
    func updateNotificationPreference(
        _ preference: NotificationPreference,
        isOn: Bool,
        id: UUID
    ) async throws -> Profile {
        try await client
            .from("profiles")
            .update([preference.column: isOn])
            .eq("id", value: id)
            .select()
            .single()
            .execute()
            .value
    }

    /// The member directory.
    ///
    /// Goes through the `directory_members()` RPC (migration 0007) rather than
    /// reading `profiles` directly: the function returns only directory columns
    /// and nils out anything a member has hidden, so the show_* toggles are
    /// enforced by the database instead of by this app.
    func fetchDirectory() async throws -> [DirectoryMember] {
        try await client
            .rpc("directory_members")
            .execute()
            .value
    }
}
