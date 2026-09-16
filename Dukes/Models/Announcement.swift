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
