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

    /// Permanently delete the current member's account (auth user + all owned
    /// data cascades). After this, the session is invalid and the app signs out.
    func deleteAccount() async throws {
        try await client.rpc("delete_my_account").execute()
    }
}
