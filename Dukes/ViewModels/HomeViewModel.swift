//
//  HomeViewModel.swift
//  Dukes
//
//  Loads Home content: hero gallery, announcements (primary), and compact
//  teasers for the next event and newest partner.
//

import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var announcements: [Announcement] = []
    private(set) var nextEvent: Event?
    private(set) var newestPartner: Partner?

    func load() async {
        if announcements.isEmpty { state = .loading }
        do {
            async let announcements = HomeService.shared.recentAnnouncements()
            async let event = HomeService.shared.nextEvent()
            async let partner = HomeService.shared.newestPartner()

            self.announcements = try await announcements
            self.nextEvent = try await event
            self.newestPartner = try await partner
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}
