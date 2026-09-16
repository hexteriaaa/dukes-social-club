//
//  Report.swift
//  Dukes
//
//  A member's report of objectionable content (content moderation).
//

import Foundation

struct Report: Identifiable, Codable, Hashable {
    let id: UUID
    let reporterId: UUID
    let contentType: String
    let contentReference: String?
    let reason: String
    let details: String?
    var resolved: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case reporterId = "reporter_id"
        case contentType = "content_type"
        case contentReference = "content_reference"
        case reason
        case details
        case resolved
        case createdAt = "created_at"
    }
}

/// Encodable payload for filing a report.
struct ReportInput: Encodable {
    let reporterId: UUID
    let contentType: String
    let contentReference: String?
    let reason: String
    let details: String?

    enum CodingKeys: String, CodingKey {
        case reporterId = "reporter_id"
        case contentType = "content_type"
        case contentReference = "content_reference"
        case reason
        case details
    }
}
