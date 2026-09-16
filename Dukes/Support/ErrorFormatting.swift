//
//  ErrorFormatting.swift
//  Dukes
//
//  Turns backend/auth errors into short, member-facing messages.
//

import Foundation
import Supabase

/// Produce a concise, user-friendly message for an error thrown by Supabase.
func friendlyMessage(for error: Error) -> String {
    if let authError = error as? AuthError {
        return authError.message
    }
    if let urlError = error as? URLError {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost:
            return "You appear to be offline. Check your connection and try again."
        case .timedOut:
            return "The request timed out. Please try again."
        default:
            return "A network error occurred. Please try again."
        }
    }
    return error.localizedDescription
}
