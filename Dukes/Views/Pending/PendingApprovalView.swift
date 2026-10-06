//
//  PendingApprovalView.swift
//  Dukes
//
//  Shown to a signed-in member whose status is still 'pending'.
//

import SwiftUI

struct PendingApprovalView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var isRefreshing = false
    @State private var isSigningOut = false

    private var isRejected: Bool { session.profile?.status == "rejected" }

    var body: some View {
        VStack(spacing: DukesTheme.Spacing.lg) {
            Spacer()

            Image(systemName: isRejected ? "envelope.badge" : "hourglass")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(DukesTheme.accent)

            VStack(spacing: DukesTheme.Spacing.sm) {
                Text(isRejected ? "Membership Not Approved" : "Membership Pending")
                    .font(.dukesHeadline())
                    .foregroundStyle(DukesTheme.textPrimary)

                Text(greetingName)
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textSecondary)

                Text(isRejected
                     ? "Your membership request wasn't approved at this time. Please reach out to the club if you believe this is a mistake."
                     : "Your request is being reviewed. You'll gain access to the club as soon as you're approved.")
                    .font(.dukesBody())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DukesTheme.textSecondary)
                    .padding(.top, DukesTheme.Spacing.xs)
                    .padding(.horizontal, DukesTheme.Spacing.md)
            }

            if let error = session.loadError {
                Text(error)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            VStack(spacing: DukesTheme.Spacing.md) {
                DukesPrimaryButton(title: "Check Again", isLoading: isRefreshing) {
                    Task {
                        isRefreshing = true
                        await session.reload()
                        isRefreshing = false
                    }
                }

                Button {
                    Task {
                        isSigningOut = true
                        try? await session.signOut()
                        isSigningOut = false
                    }
                } label: {
                    Text("Sign Out")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textSecondary)
                }
                .disabled(isSigningOut)

                // Pending and rejected applicants can delete their account too.
                DeleteAccountButton()
            }
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.vertical, DukesTheme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
    }

    private var greetingName: String {
        if let name = session.profile?.firstName, !name.isEmpty {
            return "Thank you, \(name)."
        }
        return "Thank you for your interest."
    }
}

#if DEBUG
#Preview {
    PendingApprovalView()
        .environment(SessionViewModel(previewRoute: .pending, profile: .preview))
}
#endif
