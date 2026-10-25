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

    /// One event, or nil if it was deleted. Used to open an event from a
    /// tapped notification.
    func fetchEvent(id: UUID) async throws -> Event? {
        let rows: [Event] = try await client
            .from("events")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Going count against the limit for every recent and upcoming event
    /// (0018), for the "Full" / "3 spots left" badges.
    func fetchSpotCounts() async throws -> [EventSpotCount] {
        try await client
            .rpc("event_spot_counts")
            .execute()
            .value
    }

    /// Spots left, the waitlist size, and the member's own resolved answer
    /// and waitlist position for one event (0018).
    func fetchRSVPSummary(eventId: UUID) async throws -> EventRSVPSummary? {
        // Decoded as one row or a set, so either SQL return shape works.
        let rows: OneOrMany<EventRSVPSummary> = try await client
            .rpc("event_rsvp_summary", params: ["target_event": eventId.uuidString])
            .execute()
            .value
        return rows.values.first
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

    /// Everyone who has answered for this event, with their name and photo:
    /// Going, then the waitlist in order, then Maybe, then Can't Go (0013,
    /// 0018). Visible to every approved member unless the event's list is
    /// admin-only.
    func fetchAttendees(eventId: UUID) async throws -> [EventAttendee] {
        try await client
            .rpc("event_attendees", params: ["target_event": eventId.uuidString])
            .execute()
            .value
    }

    /// The current member's RSVP for an event, if any. RLS returns only the
    /// caller's own RSVP rows.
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

    /// Save the member's answer and return the status the server actually
    /// stored. A Going on a full event comes back as `waitlist`: the
    /// capacity trigger (0018) decides, so callers must not assume the status
    /// they sent.
    @discardableResult
    func setRSVP(eventId: UUID, profileId: UUID, status: RSVPStatus) async throws -> RSVPStatus? {
        // Going is sent as 'waitlist', which the server reads as "Going, or the
        // waitlist if the event is full" and answers with the stored status
        // (0018). A literal 'going' is build 9's request; the server refuses it
        // on a full event so those older apps never get waitlisted silently.
        let wire = (status == .going || status == .waitlist) ? RSVPStatus.waitlist.rawValue : status.rawValue
        let input = EventRSVPInput(eventId: eventId, profileId: profileId, status: wire)
        let rows: [StatusRow] = try await client
            .from("event_rsvps")
            .upsert(input, onConflict: "event_id,profile_id")
            .select("status")
            .execute()
            .value
        return rows.first?.status.flatMap { RSVPStatus(rawValue: $0) }
    }

    /// Admin only (0018): put a member into any status — Going even when the
    /// event is full — or remove their RSVP with `status` nil. Moving someone
    /// out of Going promotes the next person on the waitlist.
    func adminSetRSVP(eventId: UUID, profileId: UUID, status: RSVPStatus?) async throws {
        try await client
            .rpc("admin_set_rsvp", params: AdminRSVPParams(
                targetEvent: eventId.uuidString,
                targetProfile: profileId.uuidString,
                newStatus: status?.rawValue
            ))
            .execute()
    }

    private struct StatusRow: Decodable {
        let status: String?
    }

    private struct AdminRSVPParams: Encodable {
        let targetEvent: String
        let targetProfile: String
        let newStatus: String?

        enum CodingKeys: String, CodingKey {
            case targetEvent = "target_event"
            case targetProfile = "target_profile"
            case newStatus = "new_status"
        }

        // Encode nil as an explicit null: that's "remove the RSVP".
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(targetEvent, forKey: .targetEvent)
            try c.encode(targetProfile, forKey: .targetProfile)
            try c.encode(newStatus, forKey: .newStatus)
        }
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

/// Decodes a function result that may arrive as a single JSON object (a
/// function returning one record), an array of them (a set-returning
/// function), or null — so the app reads it the same way whichever shape the
/// SQL uses.
struct OneOrMany<Element: Decodable>: Decodable {
    let values: [Element]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            values = []
        } else if let many = try? container.decode([Element].self) {
            values = many
        } else {
            values = [try container.decode(Element.self)]
        }
    }
}
