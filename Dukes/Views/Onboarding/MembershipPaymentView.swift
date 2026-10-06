//
//  MembershipPaymentView.swift
//  Dukes
//
//  Post-approval onboarding step 2: membership payment.
//
//  Collects the membership subscription payment via Stripe's PaymentSheet.
//  The price shown is read from Stripe (MembershipPriceService). On success,
//  a Stripe webhook records the subscription on the profile and the app
//  routes in; if the webhook is slow, a sync call asks the server to read the
//  subscription from Stripe directly.
//

import SwiftUI
import UIKit
import StripePaymentSheet

struct MembershipPaymentView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL

    private let priceService = MembershipPriceService.shared

    @State private var isSubmitting = false
    @State private var isSigningOut = false
    @State private var paymentCompleted = false
    @State private var paymentSheet: PaymentSheet?
    @State private var errorMessage: String?
    /// Neutral progress note (e.g. a payment still processing at the bank).
    @State private var statusMessage: String?
    @State private var isLoadingPortal = false
    @State private var portalError: String?

    private struct Benefit: Identifiable {
        let id = UUID()
        let icon: String
        let text: String
    }

    // Dues pay for a real-world club: in-person events, socials and partner
    // perks. Services used outside the app are paid through Stripe rather
    // than In-App Purchase (App Store Review Guideline 3.1.3(e)), so this
    // list describes those in-person benefits.
    private let benefits: [Benefit] = [
        .init(icon: "calendar", text: "Members-only events and gatherings"),
        .init(icon: "sparkles", text: "Perks at partner venues across the city"),
        .init(icon: "person.2", text: "In-person socials with fellow members"),
    ]

    private var price: MembershipPrice? { priceService.price }

    private var hasAccess: Bool { session.profile?.hasMembershipAccess == true }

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

                    priceSummary

                    // An unpaid, paused or still-pending subscription can be
                    // managed (card, invoices, cancel) from here too.
                    if session.profile?.hasLiveSubscription == true {
                        manageMembership
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.top, DukesTheme.Spacing.xl)
                .padding(.bottom, DukesTheme.Spacing.lg)
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .task { await priceService.load() }
    }

    private var header: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            DukesWordmark(size: 34, color: DukesTheme.gold, subtitleColor: DukesTheme.textSecondary)
            Text("Membership")
                .font(.dukesTitle())
                .foregroundStyle(DukesTheme.textPrimary)
            Text("Membership dues for Dukes Social Club. Your dues fund the club’s in-person events, gatherings and partner perks around the city.")
                .font(.dukesBody())
                .multilineTextAlignment(.center)
                .foregroundStyle(DukesTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, DukesTheme.Spacing.sm)
    }

    /// Membership summary. The amount and billing cadence come from Stripe,
    /// so they always match what the member is actually charged.
    private var priceSummary: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dukes Membership Dues")
                        .font(.dukesHeadline())
                        .foregroundStyle(DukesTheme.textPrimary)
                    if let price {
                        Text(price.billingCadence)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                }
                Spacer()
                if let price {
                    Text(price.longText)
                        .font(.dukesHeadline())
                        .foregroundStyle(DukesTheme.gold)
                } else if priceService.loadError == nil {
                    ProgressView().tint(DukesTheme.gold)
                }
            }

            if price == nil, let loadError = priceService.loadError {
                HStack(alignment: .firstTextBaseline, spacing: DukesTheme.Spacing.sm) {
                    Text(loadError)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                    Spacer(minLength: DukesTheme.Spacing.sm)
                    Button("Retry") {
                        Task { await priceService.load() }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DukesTheme.accent)
                    .disabled(priceService.isLoading)
                }
            }
        }
        .padding(DukesTheme.Spacing.md)
        .overlay(
            RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                .strokeBorder(DukesTheme.gold.opacity(0.4), lineWidth: 1)
        )
    }

    private var manageMembership: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Button {
                Task { await openPortal() }
            } label: {
                HStack(spacing: DukesTheme.Spacing.sm) {
                    if isLoadingPortal {
                        ProgressView().tint(DukesTheme.accent).scaleEffect(0.8)
                    } else {
                        Image(systemName: "creditcard")
                    }
                    Text("Manage Membership")
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.accent)
            }
            .disabled(isLoadingPortal)

            if let portalError {
                Text(portalError)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            }
        }
        .padding(.horizontal, DukesTheme.Spacing.md)
    }

    /// Auto-renewal terms (NY GBL § 527-a), shown right above Subscribe. Built
    /// from the Stripe price so the amount and period match what's charged.
    private func renewalTerms(for price: MembershipPrice) -> String {
        let period = price.intervalCount == 1
            ? price.interval
            : "\(price.intervalCount) \(price.interval)s"
        return "Renews automatically every \(period) at \(price.formattedAmount) until you cancel. Cancel anytime in My Profile → Manage Membership; your membership stays active through the end of the period you’ve paid for."
    }

    private var subscribeTitle: String {
        if paymentCompleted { return "Enter the Club" }
        guard let price else { return "Subscribe" }
        return "Subscribe · \(price.shortText)"
    }

    private var footer: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            if let statusMessage {
                Text(statusMessage)
                    .font(.dukesCaption())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DukesTheme.textSecondary)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            }
            if let price {
                Text(renewalTerms(for: price))
                    .font(.dukesCaption())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DukesTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DukesPrimaryButton(
                title: subscribeTitle,
                isLoading: isSubmitting,
                // Never take a payment before the member has seen its price.
                isEnabled: paymentCompleted || price != nil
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
            DeleteAccountButton()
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

    /// Ask the server to start (or resume) the subscription, then act on what
    /// it found in Stripe: pay, or route straight in if there's nothing to pay.
    private func startPayment() async {
        errorMessage = nil
        statusMessage = nil
        isSubmitting = true
        do {
            switch try await StripeService.shared.startSubscription() {
            case .requiresPayment(let clientSecret):
                presentPaymentSheet(clientSecret: clientSecret)
            case .alreadyActive:
                // Paid earlier (e.g. the app closed before the webhook landed).
                // The server has just recorded it, so a reload routes in.
                paymentCompleted = true
                await confirmMembership()
            case .processing:
                // The first payment is still with the bank; never start a second.
                paymentCompleted = true
                statusMessage = "Your payment is processing. This usually takes a few seconds."
                await confirmMembership()
            case .notNeeded:
                // Admin or complimentary: the profile already grants access.
                await session.reload()
                isSubmitting = false
                if !hasAccess {
                    errorMessage = "Your membership doesn't need a payment. Please try again in a moment."
                }
            case .none:
                // Only a sync can answer this; treat it as a failed request.
                isSubmitting = false
                errorMessage = "Something went wrong. Please try again."
            }
        } catch {
            isSubmitting = false
            errorMessage = friendlyMessage(for: error)
        }
    }

    /// Present Stripe's PaymentSheet for the subscription's first invoice.
    private func presentPaymentSheet(clientSecret: String) {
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
    }

    /// After payment, wait for the Stripe webhook to record the subscription;
    /// once it does, `session` re-routes into the app automatically. If it
    /// hasn't after a few seconds, ask the server to read the subscription
    /// from Stripe itself (repairs a late or missed webhook) and check again.
    private func confirmMembership() async {
        errorMessage = nil
        isSubmitting = true
        for attempt in 0..<6 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1.5)) }
            await session.reload()
            if hasAccess { return }
        }
        let outcome = try? await StripeService.shared.syncSubscription()
        if outcome != nil {
            await session.reload()
            if hasAccess { return }
        }
        isSubmitting = false
        statusMessage = nil
        if outcome == StripeService.SubscriptionOutcome.none {
            // Stripe has nothing paid or in flight: the payment failed (e.g.
            // after processing at the bank). Let the member pay again.
            paymentCompleted = false
            errorMessage = "Your payment didn't go through. Please try again."
            return
        }
        // Paid or still processing (or the sync itself failed): keep waiting.
        errorMessage = "Payment received — finalizing your membership. Tap “Enter the Club” in a moment if it doesn't update on its own."
    }

    private func openPortal() async {
        portalError = nil
        isLoadingPortal = true
        defer { isLoadingPortal = false }
        do {
            let url = try await StripeService.shared.createPortalURL()
            openURL(url)
        } catch {
            portalError = friendlyMessage(for: error)
        }
    }
}

#if DEBUG
#Preview {
    MembershipPaymentView()
        .environment(SessionViewModel(previewRoute: .payment, profile: .preview))
}
#endif
