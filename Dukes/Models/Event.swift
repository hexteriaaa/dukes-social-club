//
//  Event.swift
//  Dukes
//
//  Mirrors the `events` table.
//

import Foundation

struct Event: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var description: String?
    var startsAt: Date
    var location: String?
    var dressCode: String?
    var coverImageURL: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case description
        case startsAt = "starts_at"
        case location
        case dressCode = "dress_code"
        case coverImageURL = "cover_image_url"
        case createdAt = "created_at"
    }
}

/// Encodable payload for creating / updating an event (admin only).
/// Excludes DB-generated columns (id, created_at).
struct EventInput: Encodable {
    var title: String
    var description: String?
    var startsAt: Date
    var location: String?
    var dressCode: String?
    var coverImageURL: String?

    enum CodingKeys: String, CodingKey {
        case title
        case description
        case startsAt = "starts_at"
        case location
        case dressCode = "dress_code"
        case coverImageURL = "cover_image_url"
    }
}

/// Encodable payload for adding a past-event photo (admin only).
struct EventPhotoInput: Encodable {
    let eventId: UUID
    let imageURL: String

    enum CodingKeys: String, CodingKey {
        case eventId = "event_id"
        case imageURL = "image_url"
    }
}

// MARK: - RSVP

enum RSVPStatus: String, Codable, CaseIterable, Identifiable {
    case going
    case maybe
    case notGoing = "not_going"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .going: return "Going"
        case .maybe: return "Maybe"
        case .notGoing: return "Can't Go"
        }
    }

    var systemImage: String {
        switch self {
        case .going: return "checkmark.circle.fill"
        case .maybe: return "questionmark.circle.fill"
        case .notGoing: return "xmark.circle.fill"
        }
    }
}

struct EventRSVP: Identifiable, Codable, Hashable {
    let id: UUID
    let eventId: UUID
    let profileId: UUID
    var status: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case eventId = "event_id"
        case profileId = "profile_id"
        case status
        case createdAt = "created_at"
    }

    var rsvpStatus: RSVPStatus? { RSVPStatus(rawValue: status) }
}

/// Encodable payload for upserting a member's RSVP.
struct EventRSVPInput: Encodable {
    let eventId: UUID
    let profileId: UUID
    let status: String

    enum CodingKeys: String, CodingKey {
        case eventId = "event_id"
        case profileId = "profile_id"
        case status
    }
}

// MARK: - Event photos

struct EventPhoto: Identifiable, Codable, Hashable {
    let id: UUID
    let eventId: UUID
    let imageURL: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case eventId = "event_id"
        case imageURL = "image_url"
        case createdAt = "created_at"
    }
}

#if DEBUG
extension Event {
    static let preview = Event(
        id: UUID(),
        title: "An Evening at the Carlyle",
        description: "Cocktails and conversation in the Bemelmans room.",
        startsAt: Calendar.current.date(byAdding: .day, value: 6, to: Date())!,
        location: "The Carlyle, 35 E 76th St",
        dressCode: "Cocktail",
        coverImageURL: nil,
        createdAt: Date()
    )
}
#endif
