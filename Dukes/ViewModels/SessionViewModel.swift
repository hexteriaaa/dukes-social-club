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
        try await AuthService.shared.signOut()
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
