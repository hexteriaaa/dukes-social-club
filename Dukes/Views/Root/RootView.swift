//
//  RootView.swift
//  Dukes
//
//  Top-level router. Switches between the launch splash, the auth screen,
//  the pending-approval gate, and the full app based on session state.
//  Also re-checks the member's profile when the app returns to the foreground,
//  so membership changes made elsewhere (the Stripe portal, an admin) apply,
//  and reloads it when a membership notification arrives or is tapped.
//

import SwiftUI

struct RootView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(NotificationRouter.self) private var router: NotificationRouter?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            DukesTheme.background.ignoresSafeArea()

            switch session.route {
            case .loading:
                SplashView()
            case .signedOut:
                AuthView()
            case .pending:
                PendingApprovalView()
            case .guidelines:
                CommunityGuidelinesView()
            case .payment:
                MembershipPaymentView()
            case .approved:
                MainTabView()
            case .loadFailed:
                ProfileLoadFailedView()
            }
        }
        .tint(DukesTheme.accent)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.25), value: session.route)
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await session.refreshOnForeground() }
            // The notification permission may have changed in Settings.
            PushService.shared.refreshOnForeground()
        }
        .onChange(of: router?.pending) { _, destination in
            Task { await handleNotification(destination) }
        }
        .onChange(of: router?.membershipChangeCount) { _, _ in
            // "You're in" (or a trial notice) arrived while the app is open.
            Task { await session.reload() }
        }
        .onChange(of: session.route) { _, route in
            dropUnreachableNotification(for: route)
        }
    }

    /// A tapped notification. Membership news reloads the session first (an
    /// approval moves the pending screen on). Everything else is opened by
    /// MainTabView once the member is in the club.
    private func handleNotification(_ destination: NotificationRouter.Destination?) async {
        guard let destination else { return }
        if destination == .membership {
            await session.reload()
        }
        dropUnreachableNotification(for: session.route)
    }

    /// Outside the club (pending, guidelines, payment, signed out) there's
    /// nowhere to open a notification's screen; drop it rather than have it
    /// fire later, out of context. While launching, it waits.
    private func dropUnreachableNotification(for route: SessionViewModel.Route) {
        guard let router, router.pending != nil else { return }
        switch route {
        case .loading, .approved:
            break
        case .signedOut, .pending, .guidelines, .payment, .loadFailed:
            router.clear()
        }
    }
}

/// A quiet launch screen shown while we determine the auth state.
struct SplashView: View {
    var body: some View {
        DukesWordmark(size: 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Shown when we're signed in but couldn't load the member's profile.
struct ProfileLoadFailedView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var isRetrying = false

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.lg) {
            Spacer()
            DukesErrorView(message: session.loadError ?? "We couldn't load your profile.") {
                Task {
                    isRetrying = true
                    await session.reload()
                    isRetrying = false
                }
            }
            if isRetrying {
                ProgressView().tint(DukesTheme.accent)
            }
            Spacer()
            Button {
                Task { try? await session.signOut() }
            } label: {
                Text("Sign Out")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textSecondary)
            }
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.vertical, DukesTheme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
    }
}

#if DEBUG
#Preview {
    RootView()
        .environment(SessionViewModel(previewRoute: .loading))
        .environment(NotificationRouter())
}
#endif
