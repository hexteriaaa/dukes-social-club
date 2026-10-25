//
//  ForgotPasswordViewModel.swift
//  Dukes
//
//  The Forgot password sheet: email a 6-digit code, then verify it and save
//  a new password, which signs the member in. The auth calls go through
//  SessionViewModel, which holds routing until the new password is saved.
//

import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class ForgotPasswordViewModel {

    enum Step {
        /// Ask for the email and send the code.
        case email
        /// Enter the code and the new password twice.
        case code
    }

    var step: Step = .email
    var email: String
    var code = ""
    var newPassword = ""
    var confirmPassword = ""

    private(set) var isWorking = false
    var errorMessage: String?
    /// Non-error note, e.g. "We sent a new code."
    var infoMessage: String?

    init(email: String) {
        self.email = email
    }

    var cleanEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    var emailIsValid: Bool { cleanEmail.contains("@") && cleanEmail.contains(".") }

    /// Digits only (pasted codes may carry spaces).
    var cleanCode: String { code.filter(\.isNumber) }

    var passwordsMatch: Bool { newPassword == confirmPassword }

    var canReset: Bool {
        cleanCode.count >= 6 && newPassword.count >= 6 && passwordsMatch && !isWorking
    }

    // MARK: Actions

    func sendCode(using session: SessionViewModel) async {
        guard emailIsValid, !isWorking else { return }
        errorMessage = nil
        infoMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.sendPasswordResetCode(email: cleanEmail)
            step = .code
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    func resendCode(using session: SessionViewModel) async {
        guard !isWorking else { return }
        errorMessage = nil
        infoMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.sendPasswordResetCode(email: cleanEmail)
            // If an earlier code was already accepted, let that session go so
            // the new code is the one that gets checked. (No-op otherwise.)
            await session.cancelPasswordReset()
            code = ""
            infoMessage = "We sent a new code. Use the one in the latest email."
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    /// Returns true once the new password is saved (the member is signed in
    /// and the app routes in).
    func resetPassword(using session: SessionViewModel) async -> Bool {
        guard canReset else { return false }
        errorMessage = nil
        infoMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.resetPassword(email: cleanEmail, code: cleanCode, newPassword: newPassword)
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    /// Back to the email step (a typo in the address, or another account).
    /// If a code was already accepted, that session is signed out first, so
    /// the next code is checked against the new email.
    func changeEmail(using session: SessionViewModel) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        await session.cancelPasswordReset()   // no-op unless a code was accepted
        step = .email
        code = ""
        newPassword = ""
        confirmPassword = ""
        errorMessage = nil
        infoMessage = nil
    }

    private static func message(for error: Error) -> String {
        if let authError = error as? AuthError, authError.errorCode == .otpExpired {
            return "That code is incorrect or has expired. Check the latest email, or send a new code."
        }
        return friendlyMessage(for: error)
    }
}
