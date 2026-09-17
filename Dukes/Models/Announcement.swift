//
//  Announcement.swift
//  Dukes
//
//  Mirrors the `announcements` table.
//

import Foundation

struct Announcement: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var body: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case body
        case createdAt = "created_at"
    }
}

/// Payload for creating or editing an announcement (admin only, enforced by
/// the announcements_admin_write policy).
struct AnnouncementInput: Encodable {
    let title: String
    let body: String?

    enum CodingKeys: String, CodingKey {
        case title
        case body
    }

    // Encode a cleared body as an explicit null — the synthesised encoder
    // would omit the key, and an edit could never remove an existing body.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(body, forKey: .body)
    }
}

#if DEBUG
extension Announcement {
    static let preview = Announcement(
        id: UUID(),
        title: "Summer House Closing",
        body: "The club will observe reduced hours over the July 4th weekend.",
        createdAt: Date()
    )
}
#endif
