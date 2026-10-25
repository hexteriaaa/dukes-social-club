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
    /// Optional end of the event (0015); nil means only a start time is shown.
    var endsAt: Date?
    var location: String?
    var dressCode: String?
    var coverImageURL: String?
    /// Optional link the admin attaches (tickets, RSVP form, venue page).
    var linkURL: String?
    /// true = every approved member sees who's coming; false = admins only (0014).
    var rsvpListPublic: Bool
    var createdAt: Date
    /// Maximum number of members Going; nil = unlimited (0018). Past the
    /// limit, the server puts new RSVPs on a waitlist.
    var capacity: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case description
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case location
        case dressCode = "dress_code"
        case coverImageURL = "cover_image_url"
        case linkURL = "link_url"
        case rsvpListPublic = "rsvp_list_public"
        case createdAt = "created_at"
        case capacity
    }
}

extension Event {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description)
        startsAt = try c.decodeIfPresent(Date.self, forKey: .startsAt) ?? Date()
        endsAt = try c.decodeIfPresent(Date.self, forKey: .endsAt)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        dressCode = try c.decodeIfPresent(String.self, forKey: .dressCode)
        coverImageURL = try c.decodeIfPresent(String.self, forKey: .coverImageURL)
        linkURL = try c.decodeIfPresent(String.self, forKey: .linkURL)
        rsvpListPublic = try c.decodeIfPresent(Bool.self, forKey: .rsvpListPublic) ?? true
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
    }

    /// "Saturday, 17 October 2026 at 2:00 PM – 5:00 PM", collapsing the date
    /// when the event ends the same day, or spelling both out when it doesn't.
    var scheduleText: String {
        let start = startsAt.formatted(date: .complete, time: .shortened)
        guard let endsAt else { return start }
        if Calendar.current.isDate(endsAt, inSameDayAs: startsAt) {
            return "\(start) – \(endsAt.formatted(date: .omitted, time: .shortened))"
        }
        return "\(start) – \(endsAt.formatted(date: .complete, time: .shortened))"
    }

    /// Shorter form for list rows.
    var shortScheduleText: String {
        let start = startsAt.formatted(date: .abbreviated, time: .shortened)
        guard let endsAt, Calendar.current.isDate(endsAt, inSameDayAs: startsAt) else { return start }
        return "\(start) – \(endsAt.formatted(date: .omitted, time: .shortened))"
    }

    /// The link as a URL, when it's a usable web address.
    var link: URL? {
        guard let linkURL, !linkURL.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return URL(string: linkURL)
    }
}

/// Encodable payload for creating / updating an event (admin only).
/// Excludes DB-generated columns (id, created_at).
struct EventInput: Encodable {
    var title: String
    var description: String?
    var startsAt: Date
    var endsAt: Date?
    var location: String?
    var dressCode: String?
    var coverImageURL: String?
    var linkURL: String?
    var rsvpListPublic: Bool
    /// nil = unlimited spots.
    var capacity: Int?

    enum CodingKeys: String, CodingKey {
        case title
        case description
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case location
        case dressCode = "dress_code"
        case coverImageURL = "cover_image_url"
        case linkURL = "link_url"
        case rsvpListPublic = "rsvp_list_public"
        case capacity
    }

    // Every field is encoded, nils included, so clearing a field in the form
    // actually clears it (the synthesised encoder would omit the key).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(description, forKey: .description)
        try c.encode(startsAt, forKey: .startsAt)
        try c.encode(endsAt, forKey: .endsAt)
        try c.encode(location, forKey: .location)
        try c.encode(dressCode, forKey: .dressCode)
        try c.encode(coverImageURL, forKey: .coverImageURL)
        try c.encode(linkURL, forKey: .linkURL)
        try c.encode(rsvpListPublic, forKey: .rsvpListPublic)
        try c.encode(capacity, forKey: .capacity)
    }
}

/// One member's answer for an event, from the `event_attendees` RPC (0013).
struct EventAttendee: Identifiable, Codable, Hashable {
    let profileId: UUID
    var firstName: String
    var photoURL: String?
    var memberNumber: Int?
    var status: String

    var id: UUID { profileId }

    enum CodingKeys: String, CodingKey {
        case profileId = "profile_id"
        case firstName = "first_name"
        case photoURL = "photo_url"
        case memberNumber = "member_number"
        case status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileId = try c.decode(UUID.self, forKey: .profileId)
        firstName = try c.decodeIfPresent(String.self, forKey: .firstName) ?? ""
        photoURL = try c.decodeIfPresent(String.self, forKey: .photoURL)
        memberNumber = try c.decodeIfPresent(Int.self, forKey: .memberNumber)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? ""
    }

    var rsvpStatus: RSVPStatus? { RSVPStatus(rawValue: status) }

    var displayName: String {
        let trimmed = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dukes Member" : trimmed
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
    /// The waitlist (0018): a Going request on a full event lands here, and
    /// moves up to Going automatically when a spot opens. It is never an RSVP
    /// button; EventService sends it on the wire to mean "Going, or the
    /// waitlist if full" (a literal 'going' is build 9's request).
    case waitlist

    var id: String { rawValue }

    /// The answers a member can choose, in button order. (Not `allCases`:
    /// the waitlist is the server's decision, not a choice.)
    static let memberChoices: [RSVPStatus] = [.going, .maybe, .notGoing]

    /// The order of the Who's Coming groups, matching `event_attendees`.
    static let listOrder: [RSVPStatus] = [.going, .waitlist, .maybe, .notGoing]

    var label: String {
        switch self {
        case .going: return "Going"
        case .maybe: return "Maybe"
        case .notGoing: return "Can't Go"
        case .waitlist: return "Waitlist"
        }
    }

    var systemImage: String {
        switch self {
        case .going: return "checkmark.circle.fill"
        case .maybe: return "questionmark.circle.fill"
        case .notGoing: return "xmark.circle.fill"
        case .waitlist: return "hourglass.circle.fill"
        }
    }
}

/// Spots and the caller's own place for one event, from the
/// `event_rsvp_summary(target_event)` RPC (0018). It only reveals counts and
/// the caller's own position, so it works on admin-only attendee lists too.
struct EventRSVPSummary: Decodable, Hashable {
    /// nil = unlimited.
    var capacity: Int?
    var goingCount: Int
    var waitlistCount: Int
    /// The caller's resolved answer ("waitlist" after a Going on a full event).
    var myStatus: String?
    /// 1-based; nil unless the caller is on the waitlist.
    var myWaitlistPosition: Int?

    enum CodingKeys: String, CodingKey {
        case capacity
        case goingCount = "going_count"
        case waitlistCount = "waitlist_count"
        case myStatus = "my_status"
        case myWaitlistPosition = "my_waitlist_position"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
        goingCount = try c.decodeIfPresent(Int.self, forKey: .goingCount) ?? 0
        waitlistCount = try c.decodeIfPresent(Int.self, forKey: .waitlistCount) ?? 0
        myStatus = try c.decodeIfPresent(String.self, forKey: .myStatus)
        myWaitlistPosition = try c.decodeIfPresent(Int.self, forKey: .myWaitlistPosition)
    }

    var myRSVPStatus: RSVPStatus? { myStatus.flatMap { RSVPStatus(rawValue: $0) } }

    /// nil when the event has no limit.
    var spotsLeft: Int? { capacity.map { max(0, $0 - goingCount) } }

    var isFull: Bool { spotsLeft == 0 }

    /// "8 of 40 spots left" / "Full · waitlist open"; nil when unlimited.
    var capacityText: String? {
        guard let capacity, let spotsLeft else { return nil }
        if spotsLeft == 0 { return "Full · waitlist open" }
        return "\(spotsLeft) of \(capacity) spots left"
    }
}

/// Going count against the limit for one event, from `event_spot_counts()`
/// (0018), for the badges on the Events list.
struct EventSpotCount: Decodable, Hashable {
    let eventId: UUID
    var capacity: Int?
    var goingCount: Int

    enum CodingKeys: String, CodingKey {
        case eventId = "event_id"
        case capacity
        case goingCount = "going_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventId = try c.decode(UUID.self, forKey: .eventId)
        capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
        goingCount = try c.decodeIfPresent(Int.self, forKey: .goingCount) ?? 0
    }

    var isFull: Bool {
        guard let capacity else { return false }
        return goingCount >= capacity
    }

    /// "Full", or "3 spots left" once 10 or fewer remain; nil otherwise.
    var badgeText: String? {
        guard let capacity else { return nil }
        let left = max(0, capacity - goingCount)
        if left == 0 { return "Full" }
        guard left <= 10 else { return nil }
        return left == 1 ? "1 spot left" : "\(left) spots left"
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
        linkURL: nil,
        rsvpListPublic: true,
        createdAt: Date()
    )
}
#endif
