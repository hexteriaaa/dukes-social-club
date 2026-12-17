//
//  Secrets.example.swift
//  Dukes
//
//  Template for Dukes/Config/Secrets.swift, which is gitignored.
//  Copy this file to Dukes/Config/Secrets.swift and fill in your own values.
//  (It sits outside the Dukes/ folder so Xcode doesn't compile it.)
//
//  Only public keys belong here: the Supabase publishable key is safe in the
//  app because row-level security is on, and the Stripe key is the publishable
//  one. Secret keys live only in the Edge Function secrets.
//

import Foundation

enum SupabaseConfig {
    /// Your project URL, from Project Settings → API.
    static let url = "https://YOUR-PROJECT-REF.supabase.co"

    /// The publishable key (sb_publishable_…), from Project Settings → API.
    static let anonKey = "sb_publishable_YOUR_KEY"
}

enum StripeConfig {
    /// Stripe publishable key (pk_test_… or pk_live_…).
    static let publishableKey = "pk_test_YOUR_KEY"
}
