//
//  MembershipPriceService.swift
//  Dukes
//
//  Loads the membership price from the `membership-price` Edge Function
//  (which reads it from Stripe) and keeps it in memory for the rest of the
//  app session. It's @Observable, so any view that reads `price` updates as
//  soon as it arrives.
//

import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class MembershipPriceService {
    static let shared = MembershipPriceService()

    /// nil until the first successful load.
    private(set) var price: MembershipPrice?
    /// Member-facing reason the last load failed; cleared when a new one starts.
    private(set) var loadError: String?
    private(set) var isLoading = false

    @ObservationIgnored private let client = SupabaseManager.shared
    @ObservationIgnored private var inFlight: Task<MembershipPrice, Error>?

    private init() {}

    /// Load the price once per app session. Safe to call from every screen's
    /// `.task`: returns the cached price, or joins a request already running.
    /// Returns nil on failure, with `loadError` set for an inline retry.
    @discardableResult
    func load() async -> MembershipPrice? {
        if let price { return price }
        if let inFlight { return try? await inFlight.value }

        // Unstructured on purpose: a screen disappearing mid-load (its `.task`
        // cancelled) shouldn't throw away a price the next screen needs.
        let task = Task<MembershipPrice, Error> {
            try await self.client.functions.invoke("membership-price")
        }
        inFlight = task
        isLoading = true
        loadError = nil
        defer {
            inFlight = nil
            isLoading = false
        }
        do {
            let loaded = try await task.value
            price = loaded
            return loaded
        } catch {
            loadError = friendlyMessage(for: error)
            return nil
        }
    }
}
