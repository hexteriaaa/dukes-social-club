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
        // The badges are an extra; a failure there never hides the list.
        async let counts = try? EventService.shared.fetchSpotCounts()
        do {
            events = try await EventService.shared.fetchEvents()
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
        if let fresh = await counts {
            spotCounts = Self.byEvent(fresh)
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
