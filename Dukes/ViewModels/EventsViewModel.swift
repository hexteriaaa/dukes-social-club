//
//  EventsViewModel.swift
//  Dukes
//
//  Loads events and splits them into upcoming / past.
//

import Foundation
import Observation

@MainActor
@Observable
final class EventsViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var events: [Event] = []

    var upcoming: [Event] {
        let now = Date()
        return events.filter { $0.startsAt >= now }.sorted { $0.startsAt < $1.startsAt }
    }

    var past: [Event] {
        let now = Date()
        return events.filter { $0.startsAt < now }.sorted { $0.startsAt > $1.startsAt }
    }

    func load() async {
        if events.isEmpty { state = .loading }
        do {
            events = try await EventService.shared.fetchEvents()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}
