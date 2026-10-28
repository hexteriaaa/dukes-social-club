//
//  EventsViewModel.swift
//  Dukes
//
//  Loads events and splits them into upcoming / past, plus the Going counts
//  behind the "Full" / "3 spots left" badges (0018).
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
    /// Going count against the limit, by event id. Empty if it can't be read
    /// (the list then simply shows no badges).
    private(set) var spotCounts: [UUID: EventSpotCount] = [:]
    /// Bumped by every load; only the newest one writes its result.
    private var loadGeneration = 0

    var upcoming: [Event] {
        let now = Date()
        return events.filter { $0.startsAt >= now }.sorted { $0.startsAt < $1.startsAt }
    }

    var past: [Event] {
        let now = Date()
        return events.filter { $0.startsAt < now }.sorted { $0.startsAt > $1.startsAt }
    }

    /// The Going count against the limit for an event, if it has one.
    func spots(for event: Event) -> EventSpotCount? {
        spotCounts[event.id]
    }

    func load() async {
        if events.isEmpty { state = .loading }
        loadGeneration &+= 1
        let generation = loadGeneration
        // The badges are an extra; a failure there never hides the list.
        async let counts = try? EventService.shared.fetchSpotCounts()
        do {
            let fresh = try await EventService.shared.fetchEvents()
            let freshCounts = await counts
            // A newer load started meanwhile (a second pull, the tab coming
            // back): its result wins, even if this one finishes later.
            guard generation == loadGeneration else { return }
            events = fresh
            if let freshCounts {
                spotCounts = Self.byEvent(freshCounts)
            }
            // Written once, last: the list redraws when the load is done
            // (re-splitting Upcoming and Past) rather than mid-pull.
            state = .loaded
        } catch {
            guard generation == loadGeneration else { return }
            if isCancellation(error) {
                // The view went away mid-load; `.task` retries when it
                // reappears. Never show that as an error.
                if events.isEmpty { state = .idle }
            } else {
                state = .failed(friendlyMessage(for: error))
            }
        }
    }

    /// Re-reads only the Going counts, e.g. on coming back from an event
    /// where an RSVP or an admin move may have changed the spots left.
    func refreshSpotCounts() async {
        guard let fresh = try? await EventService.shared.fetchSpotCounts() else { return }
        spotCounts = Self.byEvent(fresh)
    }

    private static func byEvent(_ counts: [EventSpotCount]) -> [UUID: EventSpotCount] {
        Dictionary(counts.map { ($0.eventId, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
