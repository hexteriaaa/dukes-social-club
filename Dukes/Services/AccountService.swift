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

    /// Permanently delete the current member's account through the
    /// `delete-account` Edge Function, which runs server-side in order:
    /// cancels any Stripe subscription (so a deleted member is never charged
    /// again; if that fails, nothing is deleted), removes their uploaded
    /// photos from Storage, then deletes the auth user, which cascades every
    /// table row. After this the session is invalid and the app signs out.
    func deleteAccount() async throws {
        try await client.functions.invoke(
            "delete-account",
            options: FunctionInvokeOptions(method: .post)
        )
    }
}
