//
//  RootView.swift
//  Dukes
//
//  Top-level router. Switches between the launch splash, the auth screen,
//  the pending-approval gate, and the full app based on session state.
//  Also re-checks the member's profile when the app returns to the foreground,
//  so membership changes made elsewhere (the Stripe portal, an admin) apply.
//

import SwiftUI

struct RootView: View {
    @Environment(SessionViewModel.self) private var session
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
}
#endif
