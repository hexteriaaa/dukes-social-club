//
//  AccountService.swift
//  Dukes
//
//  Account-level operations, including permanent account deletion.
//

import Foundation
import Supabase

@MainActor
final class AccountService {
    static let shared = AccountService()

    private let client = SupabaseManager.shared
    private init() {}

    /// Permanently delete the current member's account. Their uploaded photos
    /// are removed from Storage first (best effort — the auth-user delete
    /// cascades every table row, but never reaches Storage), then the auth user.
    /// After this the session is invalid and the app signs out.
    func deleteAccount() async throws {
        if let userID = AuthService.shared.currentUserID {
            await StorageService.shared.removeAllMedia(for: userID)
        }
        try await client.rpc("delete_my_account").execute()
    }
}
