//
//  AuthViewModel.swift
//  Dukes
//
//  Form state and validation for the sign in / sign up screen. The actual
//  auth calls are delegated to SessionViewModel (passed in at submit time),
//  which owns the app's routing.
//

import Foundation
import Observation

@MainActor
@Observable
final class AuthViewModel {

    enum Mode: String {
        case signIn
        case signUp

        var title: String { self == .signIn ? "Sign In" : "Request Access" }
        var actionTitle: String { self == .signIn ? "Sign In" : "Create Account" }
        var togglePrompt: String {
            self == .signIn ? "New to Dukes? Request access" : "Already a member? Sign in"
        }
    }

    var mode: Mode = .signIn
    var email = ""
    var password = ""
    var firstName = ""

    var isSubmitting = false
    var errorMessage: String?
    /// Non-error informational message (e.g. "check your email to confirm").
    var infoMessage: String?

    var isValid: Bool {
        let emailOK = email.contains("@") && email.contains(".")
        let passwordOK = password.count >= 6
        let nameOK = mode == .signIn || !firstName.trimmingCharacters(in: .whitespaces).isEmpty
        return emailOK && passwordOK && nameOK
    }

    func toggleMode() {
        mode = (mode == .signIn) ? .signUp : .signIn
        errorMessage = nil
        infoMessage = nil
    }

    func submit(using session: SessionViewModel) async {
        guard isValid else { return }
        errorMessage = nil
        infoMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }

        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            switch mode {
            case .signIn:
                try await session.signIn(email: cleanEmail, password: password)
                // On success, SessionViewModel's auth listener re-routes the app.
            case .signUp:
                let sessionActive = try await session.signUp(
                    email: cleanEmail, password: password, firstName: cleanName
                )
                if sessionActive {
                    // Auth listener re-routes to the pending gate automatically.
                } else {
                    // Email confirmation is enabled: no session yet, no auth event.
                    // Tell the member to confirm, and drop them back to sign-in.
                    infoMessage = "Account created. Check your email to confirm, then sign in."
                    mode = .signIn
                    password = ""
                }
            }
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }
}
