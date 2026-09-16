//
//  EventDetailViewModel.swift
//  Dukes
//
//  Loads an event's photos and the member's RSVP, and updates the RSVP.
//

import Foundation
import Observation

@MainActor
@Observable
final class EventDetailViewModel {

    let event: Event
    private(set) var photos: [EventPhoto] = []
    private(set) var myStatus: RSVPStatus?

    private(set) var isLoading = false
    var isSavingRSVP = false
    var errorMessage: String?

    init(event: Event) {
        self.event = event
    }

    var isUpcoming: Bool { event.startsAt >= Date() }

    func load(profileId: UUID?) async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let photos = EventService.shared.fetchPhotos(eventId: event.id)
            if let profileId {
                async let rsvp = EventService.shared.fetchMyRSVP(eventId: event.id, profileId: profileId)
                self.myStatus = try await rsvp?.rsvpStatus
            }
            self.photos = try await photos
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    func setRSVP(_ status: RSVPStatus, profileId: UUID) async {
        errorMessage = nil
        let previous = myStatus
        myStatus = status // optimistic
        isSavingRSVP = true
        defer { isSavingRSVP = false }
        do {
            try await EventService.shared.setRSVP(eventId: event.id, profileId: profileId, status: status)
        } catch {
            myStatus = previous
            errorMessage = friendlyMessage(for: error)
        }
    }
}
