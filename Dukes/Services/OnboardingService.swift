//
//  OnboardingService.swift
//  Dukes
//
//  Advances a member through the post-approval onboarding steps.
//

import Foundation
import Supabase

@MainActor
final class OnboardingService {
    static let shared = OnboardingService()

    private let client = SupabaseManager.shared
    private init() {}

    func acceptGuidelines() async throws {
        try await client.rpc("accept_guidelines").execute()
    }

    /// PLACEHOLDER for Stripe. Replace with real payment + webhook activation.
    func activateMembership() async throws {
        try await client.rpc("activate_membership_placeholder").execute()
    }
}
