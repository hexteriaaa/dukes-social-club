//
//  HomeViewModel.swift
//  Dukes
//
//  Loads the announcements pinned above the feed on Home. The feed itself is
//  FeedViewModel.
//

import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {

    private(set) var announcements: [Announcement] = []

    /// Announcements are a header above the feed, so a failure here stays
    /// quiet rather than replacing the feed with an error.
    func load() async {
        if let latest = try? await HomeService.shared.recentAnnouncements(limit: 2) {
            announcements = latest
        }
    }
}
