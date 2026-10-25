//
//  SessionViewModel.swift
//  Dukes
//
//  The app's top-level authentication + routing state. It listens to Supabase
//  auth changes, loads the signed-in member's profile, and decides which of the
//  four top-level destinations the app should show.
//

import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class SessionViewModel {

    enum Route: Equatable {
        case loading            // determining auth state at launch
        case signedOut          // show sign in / sign up
        case pending            // logged in, awaiting approval (or rejected)
        case guidelines         // approved, must accept community guidelines
        case payment            // guidelines accepted, membership not yet active
        case approved           // full app
        case loadFailed         // logged in, but couldn't load the profile (retryable)
    }

    private(set) var route: Route = .loading
    private(set) var profile: Profile?

    /// Non-fatal error surfaced when a profile fetch fails.
    var loadError: String?

    private var authListenerTask: Task<Void, Never>?

    /// When the profile was last fetched, so returning to the foreground only
    /// re-checks it once a minute rather than on every app switch.
    private var lastProfileLoad: Date?
    private static let foregroundRefreshInterval: TimeInterval = 60

    /// True from verifying a password-reset code (which signs the member in)
    /// until their new password is saved. Routing waits meanwhile, so the
    /// reset sheet stays up to show a password error instead of the app
    /// jumping in underneath it.
    @ObservationIgnored private var isResettingPassword = false

    init() {
        listenForAuthChanges()
    }

    #if DEBUG
    /// Preview-only initializer: fixed state, no live auth listener.
    init(previewRoute: Route, profile: Profile? = nil) {
        self.route = previewRoute
        self.profile = profile
    }
    #endif

    // No deinit: the single real SessionViewModel is created once in DukesApp and
    // lives for the app's entire lifetime, and preview instances never start the
    // listener. A @MainActor-isolated property also can't be touched from a
    // nonisolated deinit under strict concurrency.

    // MARK: Auth actions (throw so the UI can show inline errors)

    func signIn(email: String, password: String) async throws {
        try await AuthService.shared.signIn(email: email, password: password)
    }

    /// Returns true if a session is now active; false if the account awaits email confirmation.
    @discardableResult
    func signUp(email: String, password: String, firstName: String) async throws -> Bool {
        try await AuthService.shared.signUp(email: email, password: password, firstName: firstName)
    }

    func signOut() async throws {
        // Detach this phone from the member first: unregister_device needs
        // their session, which the sign-out ends. (Bounded; never blocks.)
        await PushService.shared.unregisterDevice()
        try await AuthService.shared.signOut()
    }

    /// Permanently delete the account (the delete-account Edge Function),
    /// then clear the local session. Throws, with nothing deleted, when the
    /// server refuses — e.g. 409 for the club's only admin.
    func deleteAccount() async throws {
        // Like signing out: unregister while the session still exists.
        await PushService.shared.unregisterDevice()
        do {
            try await AccountService.shared.deleteAccount()
        } catch {
            // Still a member: keep notifications coming to this phone.
            PushService.shared.registerDeviceIfNeeded()
            throw error
        }
        // The account is gone; clear the local session (routes to sign-in).
        try? await AuthService.shared.signOut()
    }

    // MARK: Forgot password

    /// Email a 6-digit reset code.
    func sendPasswordResetCode(email: String) async throws {
        try await AuthService.shared.sendPasswordReset(email: email)
    }

    /// Verify the emailed code (which signs the member in), save the new
    /// password, then route into the app. If the password is rejected after
    /// the code was accepted, the member stays on the reset sheet with the
    /// session held, and a retry only re-sends the password (codes are
    /// single-use).
    func resetPassword(email: String, code: String, newPassword: String) async throws {
        isResettingPassword = true
        do {
            // Reuse a held session only if it belongs to this email. Otherwise
            // verify this email's code, which replaces whatever session is held,
            // so the new password never lands on a different account.
            let heldEmail = AuthService.shared.currentUserEmail
            if AuthService.shared.currentUserID == nil
                || heldEmail?.caseInsensitiveCompare(email) != .orderedSame {
                try await AuthService.shared.verifyPasswordResetCode(email: email, code: code)
            }
            try await AuthService.shared.updatePassword(newPassword)
        } catch {
            // Only keep holding the route if the code got us a session.
            if AuthService.shared.currentUserID == nil { isResettingPassword = false }
            throw error
        }
        isResettingPassword = false
        await loadProfile()
    }

    /// The reset sheet closed before the new password was saved. If the
    /// code had already signed the member in, sign out again so the app
    /// matches the sign-in screen they're looking at.
    func cancelPasswordReset() async {
        guard isResettingPassword else { return }
        isResettingPassword = false
        if AuthService.shared.currentUserID != nil {
            try? await signOut()
        }
    }

    // MARK: Profile

    /// Re-fetch the current user's profile and re-route. Used by the pending
    /// screen's "Check again" button and after profile edits.
    func reload() async {
        await loadProfile()
    }

    /// Replace the cached profile in place (after an edit) without a round-trip.
    func setProfile(_ profile: Profile) {
        self.profile = profile
        route = destination(for: profile)
    }

    /// Called when the app returns to the foreground. Re-fetches the profile
    /// (at most once a minute) so a membership that lapsed or was canceled in
    /// the Stripe portal — or one that just activated — re-routes the member
    /// without a cold launch.
    func refreshOnForeground() async {
        guard AuthService.shared.currentUserID != nil else { return }
        // Launch and sign-in load the profile themselves.
        guard route != .loading, route != .signedOut else { return }
        if let lastProfileLoad,
           Date().timeIntervalSince(lastProfileLoad) < Self.foregroundRefreshInterval {
            return
        }
        await loadProfile()
    }

    // MARK: Onboarding steps

    func acceptGuidelines() async throws {
        try await OnboardingService.shared.acceptGuidelines()
        await loadProfile()
    }

    // MARK: Private

    /// The destination for an approved member depends on onboarding progress:
    /// accept guidelines, then have membership access, then the full app.
    private func destination(for profile: Profile) -> Route {
        guard profile.isApproved else { return .pending }
        if !profile.hasAcceptedGuidelines { return .guidelines }
        // Admins and comped members (founding members who already paid the club
        // directly) skip the paywall permanently; trial members skip it until
        // their trial runs out; everyone else needs a subscription Stripe
        // reports as active (or still retrying the card). The server enforces
        // the same rule on every content read (0016).
        return profile.hasMembershipAccess ? .approved : .payment
    }

    private func listenForAuthChanges() {
        authListenerTask = Task { [weak self] in
            for await (event, session) in SupabaseManager.shared.auth.authStateChanges {
                guard let self else { return }
                switch event {
                case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                    if session != nil {
                        // A password reset in progress routes in itself once
                        // the new password is saved.
                        if self.isResettingPassword { continue }
                        await self.loadProfile()
                    } else {
                        self.profile = nil
                        self.route = .signedOut
                    }
                case .signedOut:
                    self.profile = nil
                    self.route = .signedOut
                default:
                    break
                }
            }
        }
    }

    private func loadProfile() async {
        guard let uid = AuthService.shared.currentUserID else {
            route = .signedOut
            return
        }
        lastProfileLoad = Date()
        do {
            let profile = try await ProfileService.shared.fetchProfile(id: uid)
            self.profile = profile
            self.loadError = nil
            self.route = destination(for: profile)
            // Pending members too: their "You're in" arrives as a push.
            // Runs in the background; never delays routing.
            PushService.shared.registerDeviceIfNeeded()
        } catch {
            // Authenticated, but the profile fetch failed (offline, timeout, 5xx).
            // Never downgrade an already-approved member on a transient error —
            // keep their last-known onboarding-aware route. Otherwise show a
            // dedicated retryable "couldn't load" screen rather than implying the
            // membership is under review.
            self.loadError = friendlyMessage(for: error)
            if let cached = profile, cached.isApproved {
                self.route = destination(for: cached)
            } else {
                self.route = .loadFailed
            }
        }
    }
}
