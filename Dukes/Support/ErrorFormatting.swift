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
    if let postgrestError = error as? PostgrestError,
       postgrestError.code == "42501" || postgrestError.message.contains("row-level security") {
        // An RLS rejection: usually content that was removed, or a member who
        // blocked you, since this screen loaded. Never show raw Postgres text.
        return "That's no longer available. Pull down to refresh."
    }
    return error.localizedDescription
}

/// True when a request was cancelled because its view went away (switching
/// tabs, presenting a full-screen cover). These aren't failures and should
/// never surface as an error banner.
func isCancellation(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let urlError = error as? URLError, urlError.code == .cancelled { return true }
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
}
