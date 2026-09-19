//
//  EventService.swift
//  Dukes
//
//  Events, RSVPs, and event photos.
//

import Foundation
import Supabase

@MainActor
final class EventService {
    static let shared = EventService()

    private let client = SupabaseManager.shared
    private init() {}

    func fetchEvents() async throws -> [Event] {
        try await client
            .from("events")
            .select()
            .order("starts_at", ascending: true)
            .execute()
            .value
    }

    func fetchPhotos(eventId: UUID) async throws -> [EventPhoto] {
        try await client
            .from("event_photos")
            .select()
            .eq("event_id", value: eventId)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// The current member's RSVP for an event, if any. RLS returns only the
    /// caller's own RSVP rows.
    /// Everyone who has answered for this event, with their name and photo.
    /// Visible to every approved member (0013).
    func fetchAttendees(eventId: UUID) async throws -> [EventAttendee] {
        try await client
            .rpc("event_attendees", params: ["target_event": eventId.uuidString])
            .execute()
            .value
    }

    func fetchMyRSVP(eventId: UUID, profileId: UUID) async throws -> EventRSVP? {
        let rows: [EventRSVP] = try await client
            .from("event_rsvps")
            .select()
            .eq("event_id", value: eventId)
            .eq("profile_id", value: profileId)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func setRSVP(eventId: UUID, profileId: UUID, status: RSVPStatus) async throws {
        let input = EventRSVPInput(eventId: eventId, profileId: profileId, status: status.rawValue)
        try await client
            .from("event_rsvps")
            .upsert(input, onConflict: "event_id,profile_id")
            .execute()
    }

    // MARK: Admin CRUD (RLS restricts these to admins)

    @discardableResult
    func createEvent(_ input: EventInput) async throws -> Event {
        try await client
            .from("events")
            .insert(input)
            .select()
            .single()
            .execute()
            .value
    }

    @discardableResult
    func updateEvent(id: UUID, _ input: EventInput) async throws -> Event {
        try await client
            .from("events")
            .update(input)
            .eq("id", value: id)
            .select()
            .single()
            .execute()
            .value
    }

    func deleteEvent(id: UUID) async throws {
        try await client
            .from("events")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    @discardableResult
    func addPhoto(eventId: UUID, imageURL: String) async throws -> EventPhoto {
        let input = EventPhotoInput(eventId: eventId, imageURL: imageURL)
        return try await client
            .from("event_photos")
            .insert(input)
            .select()
            .single()
            .execute()
            .value
    }

    func deletePhoto(id: UUID) async throws {
        try await client
            .from("event_photos")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}
