//
//  AuthService.swift
//  Dukes
//
//  Thin wrapper over Supabase Auth: sign up, sign in, sign out, password
//  reset, and access to the current user. The profile row itself is created
//  automatically by a database trigger (see the SQL migration), so sign-up
//  only needs to pass the member's first name along as user metadata.
//

import Foundation
import Supabase

@MainActor
final class AuthService {
    static let shared = AuthService()

    private let client = SupabaseManager.shared
    private init() {}

    /// The signed-in auth user's id, if any (synchronous, no network).
    var currentUserID: UUID? { client.auth.currentUser?.id }

    /// The signed-in auth user's email, if any (synchronous, no network).
    var currentUserEmail: String? { client.auth.currentUser?.email }

    /// Returns true if sign-up produced an active session (email confirmation off),
    /// false if the account was created but awaits email confirmation.
    @discardableResult
    func signUp(email: String, password: String, firstName: String) async throws -> Bool {
        let response = try await client.auth.signUp(
            email: email,
            password: password,
            data: ["first_name": .string(firstName)]
        )
        return response.session != nil
    }

    func signIn(email: String, password: String) async throws {
        try await client.auth.signIn(email: email, password: password)
    }

    func signOut() async throws {
        try await client.auth.signOut()
    }

    // MARK: Forgot password (6-digit email code)
    //
    // The Reset Password email template must include {{ .Token }} so the
    // member gets a code to type, not just a link.

    /// Email a password-reset code. Succeeds whether or not an account uses
    /// the address, so the response never reveals who is a member.
    func sendPasswordReset(email: String) async throws {
        try await client.auth.resetPasswordForEmail(email)
    }

    /// Exchange the emailed code for a session (signs the member in).
    func verifyPasswordResetCode(email: String, code: String) async throws {
        try await client.auth.verifyOTP(email: email, token: code, type: .recovery)
    }

    /// Set a new password for the signed-in member.
    func updatePassword(_ password: String) async throws {
        try await client.auth.update(user: UserAttributes(password: password))
    }
}
