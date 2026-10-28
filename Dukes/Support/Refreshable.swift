//
//  Refreshable.swift
//  Dukes
//
//  Pull to refresh whose reload SwiftUI can't cut short, and whose spinner
//  always lets go within 15 seconds.
//

import SwiftUI

extension View {
    /// `.refreshable`, with the reload in its own task.
    ///
    /// SwiftUI can cancel a refresh's task while it runs (a redraw mid-pull,
    /// leaving the tab), which could stop a reload halfway and leave a screen
    /// on its spinner. Here SwiftUI can't cancel the reload. The pull spinner
    /// waits for it, but lets go if SwiftUI cancels the refresh or after 15
    /// seconds; a reload still running then shows its results when it
    /// finishes.
    func dukesRefreshable(_ reload: @escaping @MainActor () async -> Void) -> some View {
        refreshable {
            let (done, continuation) = AsyncStream<Void>.makeStream()
            Task {
                await reload()
                continuation.finish()
            }
            let limit = Task {
                try? await Task.sleep(for: .seconds(15))
                continuation.finish()
            }
            // Ends when the reload finishes, at the limit, or as soon as
            // this refresh is cancelled.
            for await _ in done {}
            limit.cancel()
        }
    }
}
