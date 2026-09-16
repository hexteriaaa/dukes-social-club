//
//  Partner.swift
//  Dukes
//
//  Mirrors the `partners` table.
//

import Foundation

struct Partner: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var category: String?
    var description: String?
    var perkDescription: String?
    var redemptionInstructions: String?
    var imageURL: String?
    var address: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case category
        case description
        case perkDescription = "perk_description"
        case redemptionInstructions = "redemption_instructions"
        case imageURL = "image_url"
        case address
        case createdAt = "created_at"
    }
}

/// Encodable payload for creating / updating a partner (admin only).
/// Excludes DB-generated columns (id, created_at).
struct PartnerInput: Encodable {
    var name: String
    var category: String?
    var description: String?
    var perkDescription: String?
    var redemptionInstructions: String?
    var imageURL: String?
    var address: String?

    enum CodingKeys: String, CodingKey {
        case name
        case category
        case description
        case perkDescription = "perk_description"
        case redemptionInstructions = "redemption_instructions"
        case imageURL = "image_url"
        case address
    }
}

#if DEBUG
extension Partner {
    static let preview = Partner(
        id: UUID(),
        name: "Maison Close",
        category: "Wine Bar",
        description: "A candlelit natural-wine bar in NoHo.",
        perkDescription: "A complimentary glass on arrival for members and one guest.",
        redemptionInstructions: "Show your Dukes card to the maître d’.",
        imageURL: nil,
        address: "12 Bond St",
        createdAt: Date()
    )
}
#endif
