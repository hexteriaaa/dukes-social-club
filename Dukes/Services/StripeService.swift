//
//  StripeService.swift
//  Dukes
//
//  Talks to the Stripe Edge Functions: `create-subscription` starts (or
//  resumes) the membership subscription and hands back the PaymentIntent
//  client secret for PaymentSheet, and `create-portal-session` opens Stripe's
//  Customer Portal.
//

import Foundation
import Supabase

@MainActor
final class StripeService {
    static let shared = StripeService()

    private let client = SupabaseManager.shared
    private init() {}

    /// What `create-subscription` decided. The server checks Stripe first, so
    /// a member who already paid is never asked to pay twice.
    enum SubscriptionOutcome: Equatable {
        /// Present PaymentSheet with this PaymentIntent client secret.
        case requiresPayment(clientSecret: String)
        /// Stripe already has an access-granting subscription; the profile was
        /// just updated from it, so reloading the profile routes into the club.
        case alreadyActive
        /// A first payment is still being processed by the bank.
        case processing
        /// Admin or complimentary: nothing to pay.
        case notNeeded
        /// Sync only: no subscription that grants access or is in flight.
        case none
    }

    private enum Mode: String {
        case create, sync
    }

    private struct ModeBody: Encodable {
        let mode: String
    }

    private struct SubscriptionResponse: Decodable {
        /// Optional so a pre-billing-package server (which only sent
        /// clientSecret) still works: no status + a secret = requires_payment.
        let status: String?
        let clientSecret: String?
        let subscriptionId: String?
        let subscriptionStatus: String?
    }

    /// The response didn't match the contract (e.g. a newer server status).
    private struct UnexpectedResponse: LocalizedError {
        var errorDescription: String? { "Something went wrong. Please try again." }
    }

    /// Start the member's subscription, or pick up the one they already have:
    /// reuses an unpaid first invoice, and never creates a second subscription
    /// while one is active or its payment is processing.
    func startSubscription() async throws -> SubscriptionOutcome {
        try await invokeSubscription(.create)
    }

    /// Ask the server to re-read the member's subscription from Stripe and
    /// update their profile. Never creates or cancels anything; used after
    /// payment in case the Stripe webhook is late or was missed.
    func syncSubscription() async throws -> SubscriptionOutcome {
        try await invokeSubscription(.sync)
    }

    private func invokeSubscription(_ mode: Mode) async throws -> SubscriptionOutcome {
        let response: SubscriptionResponse = try await client.functions.invoke(
            "create-subscription",
            options: FunctionInvokeOptions(body: ModeBody(mode: mode.rawValue))
        )
        switch response.status ?? "requires_payment" {
        case "requires_payment":
            guard let clientSecret = response.clientSecret, !clientSecret.isEmpty else {
                throw UnexpectedResponse()
            }
            return .requiresPayment(clientSecret: clientSecret)
        case "already_active": return .alreadyActive
        case "processing": return .processing
        case "not_needed": return .notNeeded
        case "none": return .none
        default: throw UnexpectedResponse()
        }
    }

    private struct PortalResponse: Decodable {
        let url: String
    }

    /// Returns a Stripe Customer Portal URL where the member can view invoices,
    /// update their card, or cancel their membership.
    func createPortalURL() async throws -> URL {
        let response: PortalResponse = try await client.functions.invoke("create-portal-session")
        guard let url = URL(string: response.url) else {
            throw URLError(.badURL)
        }
        return url
    }
}
