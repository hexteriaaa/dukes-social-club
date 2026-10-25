//
//  EventDetailViewModel.swift
//  Dukes
//
//  Loads an event's photos, the member's RSVP and the attendee list, and
//  updates the RSVP. For events with a limit it also tracks the spots left
//  and the member's place on the waitlist (0018), and lets admins move
//  attendees between Going and the waitlist.
//

import Foundation
import Observation

@MainActor
@Observable
final class EventDetailViewModel {

    let event: Event
    private(set) var photos: [EventPhoto] = []
    private(set) var myStatus: RSVPStatus?
    private(set) var attendees: [EventAttendee] = []
    /// Spots, the waitlist size and the member's own place on it. nil until
    /// loaded (or if the summary can't be read); the RSVP still works.
    private(set) var summary: EventRSVPSummary?

    private(set) var isLoading = false
    var isSavingRSVP = false
    /// Attendees an admin is moving or removing right now.
    private(set) var updatingAttendees: Set<UUID> = []
    var errorMessage: String?

    init(event: Event) {
        self.event = event
    }

    var isUpcoming: Bool { event.startsAt >= Date() }

    /// The event has a limit and every spot is taken.
    var isFull: Bool { summary?.isFull == true }

    /// The event has a limit (so a waitlist can exist).
    var hasCapacity: Bool { (summary?.capacity ?? event.capacity) != nil }

    /// "You're #3 on the waitlist" position, when the member is on it.
    var myWaitlistPosition: Int? {
        myStatus == .waitlist ? summary?.myWaitlistPosition : nil
    }

    func load(profileId: UUID?) async {
        isLoading = true
        defer { isLoading = false }
        // The counts are an extra: if they can't be read the event, the RSVP
        // buttons and the attendee list still work.
        async let summary = try? EventService.shared.fetchRSVPSummary(eventId: event.id)
        do {
            async let photos = EventService.shared.fetchPhotos(eventId: event.id)
            async let attendees = EventService.shared.fetchAttendees(eventId: event.id)
            if let profileId {
                async let rsvp = EventService.shared.fetchMyRSVP(eventId: event.id, profileId: profileId)
                self.myStatus = try await rsvp?.rsvpStatus
            }
            self.photos = try await photos
            self.attendees = try await attendees
        } catch {
            if !isCancellation(error) {
                errorMessage = friendlyMessage(for: error)
            }
        }
        apply(await summary)
    }

    /// Attendees for one answer, in the order the RPC returned them (the
    /// waitlist in line order).
    func attendees(for status: RSVPStatus) -> [EventAttendee] {
        attendees.filter { $0.rsvpStatus == status }
    }

    func setRSVP(_ status: RSVPStatus, profileId: UUID) async {
        // Tapping the current answer again changes nothing — including
        // Going (or Join Waitlist) while already on the waitlist, which would
        // only re-request the same place.
        if status == myStatus { return }
        if status == .going, myStatus == .waitlist { return }

        errorMessage = nil
        let previous = myStatus
        // Optimistic. On a full event a Going lands on the waitlist; the
        // server decides either way and the result replaces this.
        myStatus = (status == .going && isFull) ? .waitlist : status
        isSavingRSVP = true
        defer { isSavingRSVP = false }
        do {
            let stored = try await EventService.shared.setRSVP(eventId: event.id, profileId: profileId, status: status)
            if let stored { myStatus = stored }
            // Spots, the member's waitlist place and the list all moved.
            await refreshResponses()
        } catch {
            myStatus = previous
            errorMessage = friendlyMessage(for: error)
        }
    }

    // MARK: Admin

    /// Whether "Move to Waitlist" would actually leave the attendee waiting.
    /// Moving someone out of Going frees a spot the first in line takes at
    /// once — the same member again when nobody else is waiting and the
    /// event isn't over its limit — and waiting makes no sense while spots
    /// are open.
    func canMoveToWaitlist(_ attendee: EventAttendee) -> Bool {
        guard let summary, let capacity = summary.capacity,
              attendee.rsvpStatus != .waitlist else { return false }
        if attendee.rsvpStatus == .going {
            return summary.goingCount - 1 >= capacity || summary.waitlistCount > 0
        }
        return summary.goingCount >= capacity
    }

    /// Move an attendee to Going (even past the limit) or the waitlist, or
    /// remove their RSVP with `status` nil (`admin_set_rsvp`, 0018).
    func adminSetRSVP(_ attendee: EventAttendee, to status: RSVPStatus?) async {
        guard !updatingAttendees.contains(attendee.id) else { return }
        errorMessage = nil
        updatingAttendees.insert(attendee.id)
        defer { updatingAttendees.remove(attendee.id) }
        do {
            try await EventService.shared.adminSetRSVP(eventId: event.id, profileId: attendee.profileId, status: status)
            await refreshResponses()
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    // MARK: Private

    /// Re-read the counts, the member's own place, and Who's Coming after a
    /// change. Quiet on failure: the next load catches up.
    private func refreshResponses() async {
        async let summary = try? EventService.shared.fetchRSVPSummary(eventId: event.id)
        async let attendees = try? EventService.shared.fetchAttendees(eventId: event.id)
        if let fresh = await attendees {
            self.attendees = fresh
        }
        apply(await summary)
    }

    /// The summary's answer is the server's word on the member's status
    /// (read after any write), so it wins over the optimistic value.
    private func apply(_ fresh: EventRSVPSummary?) {
        guard let fresh else { return }
        summary = fresh
        myStatus = fresh.myRSVPStatus
    }
}
