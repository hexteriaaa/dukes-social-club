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
    /// Optional link the admin attaches (article, ticket page, form).
    var linkURL: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case body
        case linkURL = "link_url"
        case createdAt = "created_at"
    }

    /// The link as a URL, when it's a usable web address.
    var link: URL? {
        guard let linkURL, !linkURL.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return URL(string: linkURL)
    }
}

extension Announcement {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body)
        linkURL = try c.decodeIfPresent(String.self, forKey: .linkURL)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

/// Payload for creating or editing an announcement (admin only, enforced by
/// the announcements_admin_write policy).
struct AnnouncementInput: Encodable {
    let title: String
    let body: String?
    let linkURL: String?

    enum CodingKeys: String, CodingKey {
        case title
        case body
        case linkURL = "link_url"
    }

    // Encode a cleared body as an explicit null — the synthesised encoder
    // would omit the key, and an edit could never remove an existing body.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(body, forKey: .body)
        try container.encode(linkURL, forKey: .linkURL)
    }
}

#if DEBUG
extension Announcement {
    static let preview = Announcement(
        id: UUID(),
        title: "Summer House Closing",
        body: "The club will observe reduced hours over the July 4th weekend.",
        linkURL: nil,
        createdAt: Date()
    )
}
#endif
