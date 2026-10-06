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
    /// Optional link the admin attaches: website, booking, menu (0017). The
    /// synthesised decoder reads a missing key as nil, so partners still load
    /// from a database without the column.
    var linkURL: String?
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
        case linkURL = "link_url"
        case createdAt = "created_at"
    }
}

extension Partner {
    /// The link as a URL, when it's a usable web address.
    var link: URL? {
        guard let linkURL, !linkURL.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return URL(string: linkURL)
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
    var linkURL: String?

    enum CodingKeys: String, CodingKey {
        case name
        case category
        case description
        case perkDescription = "perk_description"
        case redemptionInstructions = "redemption_instructions"
        case imageURL = "image_url"
        case address
        case linkURL = "link_url"
    }

    // Every field is encoded, nils included, so clearing a field in the form
    // actually clears it (the synthesised encoder would omit the key).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(category, forKey: .category)
        try c.encode(description, forKey: .description)
        try c.encode(perkDescription, forKey: .perkDescription)
        try c.encode(redemptionInstructions, forKey: .redemptionInstructions)
        try c.encode(imageURL, forKey: .imageURL)
        try c.encode(address, forKey: .address)
        try c.encode(linkURL, forKey: .linkURL)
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
        linkURL: "https://www.maisonclose.example/reservations",
        createdAt: Date()
    )
}
#endif
