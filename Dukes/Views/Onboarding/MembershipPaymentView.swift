//
//  MembershipPaymentView.swift
//  Dukes
//
//  Post-approval onboarding step 2: membership payment.
//
//  Collects the membership subscription payment via Stripe's PaymentSheet.
//  On success, a Stripe webhook activates the membership and the app routes in.
//

import SwiftUI
import UIKit
import StripePaymentSheet

struct MembershipPaymentView: View {
    @Environment(SessionViewModel.self) private var session

    @State private var isSubmitting = false
    @State private var isSigningOut = false
    @State private var paymentCompleted = false
    @State private var paymentSheet: PaymentSheet?
    @State private var errorMessage: String?

    private struct Benefit: Identifiable {
        let id = UUID()
        let icon: String
        let text: String
    }

    private let benefits: [Benefit] = [
        .init(icon: "calendar", text: "Members-only events and gatherings"),
        .init(icon: "sparkles", text: "Exclusive partner perks across the city"),
        .init(icon: "person.2", text: "The private member directory"),
        .init(icon: "photo.on.rectangle", text: "The Dukes event gallery"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.lg) {
                    header

                    VStack(spacing: DukesTheme.Spacing.md) {
                        ForEach(benefits) { benefit in
                            HStack(spacing: DukesTheme.Spacing.md) {
                                Image(systemName: benefit.icon)
                                    .font(.system(size: 16, weight: .regular))
                                    .foregroundStyle(DukesTheme.gold)
                                    .frame(width: 26)
                                Text(benefit.text)
                                    .font(.dukesBody())
                                    .foregroundStyle(DukesTheme.textPrimary)
                                Spacer()
                            }
                        }
                    }
                    .padding(DukesTheme.Spacing.lg)
                    .background(DukesTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous)
                            .strokeBorder(DukesTheme.hairline, lineWidth: 1)
                    )

                    // Membership summary. Keep this display price in sync with the
                    // Stripe price ($15/month); the actual charge comes from Stripe.
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Dukes Membership")
                                .font(.dukesHeadline())
                                .foregroundStyle(DukesTheme.textPrimary)
                            Text("Billed monthly")
                                .font(.dukesCaption())
                                .foregroundStyle(DukesTheme.textSecondary)
                        }
                        Spacer()
                        Text("$15 / month")
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.gold)
                    }
                    .padding(DukesTheme.Spacing.md)
                    .overlay(
                        RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                            .strokeBorder(DukesTheme.gold.opacity(0.4), lineWidth: 1)
                    )
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.top, DukesTheme.Spacing.xl)
                .padding(.bottom, DukesTheme.Spacing.lg)
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
    }

    private var header: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            DukesWordmark(size: 34, color: DukesTheme.gold, subtitleColor: DukesTheme.textSecondary)
            Text("Membership")
                .font(.dukesTitle())
                .foregroundStyle(DukesTheme.textPrimary)
            Text("Complete your membership to unlock the full Dukes experience.")
                .font(.dukesBody())
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DukesTheme.Spacing.sm)
    }

    private var footer: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            if let errorMessage {
                Text(errorMessage)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            }
            DukesPrimaryButton(
                title: paymentCompleted ? "Enter the Club" : "Subscribe · $15/month",
                isLoading: isSubmitting
            ) {
                Task { paymentCompleted ? await confirmMembership() : await startPayment() }
            }
            Label("Secure payment powered by Stripe", systemImage: "lock.fill")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)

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
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.top, DukesTheme.Spacing.md)
        .padding(.bottom, DukesTheme.Spacing.lg)
        .frame(maxWidth: .infinity)
        .background(
            DukesTheme.background
                .overlay(Rectangle().fill(DukesTheme.hairline).frame(height: 1), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    /// Start the subscription and present Stripe's PaymentSheet.
    private func startPayment() async {
        errorMessage = nil
        isSubmitting = true
        do {
            let clientSecret = try await StripeService.shared.createSubscriptionClientSecret()

            var config = PaymentSheet.Configuration()
            config.merchantDisplayName = "Dukes Social Club"
            let sheet = PaymentSheet(paymentIntentClientSecret: clientSecret, configuration: config)
            paymentSheet = sheet  // retain during presentation

            guard let presenter = UIApplication.shared.topmostViewController else {
                isSubmitting = false
                errorMessage = "Couldn't open the payment sheet. Please try again."
                return
            }

            sheet.present(from: presenter) { result in
                Task { @MainActor in
                    switch result {
                    case .completed:
                        paymentCompleted = true
                        await confirmMembership()
                    case .canceled:
                        isSubmitting = false
                    case .failed(let error):
                        isSubmitting = false
                        errorMessage = friendlyMessage(for: error)
                    }
                }
            }
        } catch {
            isSubmitting = false
            errorMessage = friendlyMessage(for: error)
        }
    }

    /// After payment, wait for the Stripe webhook to activate membership; once it
    /// does, `session` re-routes into the app automatically.
    private func confirmMembership() async {
        errorMessage = nil
        isSubmitting = true
        for _ in 0..<10 {
            await session.reload()
            if session.profile?.hasActiveMembership == true { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        isSubmitting = false
        errorMessage = "Payment received — finalizing your membership. Tap “Enter the Club” in a moment if it doesn't update on its own."
    }
}

#if DEBUG
#Preview {
    MembershipPaymentView()
        .environment(SessionViewModel(previewRoute: .payment, profile: .preview))
}
#endif
