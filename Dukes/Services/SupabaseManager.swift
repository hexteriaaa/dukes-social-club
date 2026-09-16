//
//  SupabaseManager.swift
//  Dukes
//
//  One shared SupabaseClient for the whole app. Reuse `SupabaseManager.shared`
//  everywhere; never create a second client.
//

import Foundation
import Supabase

enum SupabaseManager {
    static let shared = SupabaseClient(
        supabaseURL: URL(string: SupabaseConfig.url)!,
        supabaseKey: SupabaseConfig.anonKey
    )
}
