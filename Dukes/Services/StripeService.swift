//
//  StripeService.swift
//  Dukes
//
//  Talks to the `create-subscription` Edge Function to start a membership
//  subscription and get the PaymentIntent client secret for PaymentSheet.
//

import Foundation
import Supabase

@MainActor
final class StripeService {
    static let shared = StripeService()

    private let client = SupabaseManager.shared
    private init() {}

    private struct SubscriptionResponse: Decodable {
        let clientSecret: String
        let subscriptionId: String?
    }

    /// Creates (or reuses) the member's subscription and returns the client
    /// secret PaymentSheet needs to collect and confirm payment.
    func createSubscriptionClientSecret() async throws -> String {
        let response: SubscriptionResponse = try await client.functions.invoke("create-subscription")
        return response.clientSecret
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
