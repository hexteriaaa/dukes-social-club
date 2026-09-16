//
//  GalleryPhoto.swift
//  Dukes
//
//  A curated club photo that isn't tied to any event (venue, crowd, brand
//  imagery). Mirrors the `gallery_photos` table from migration 0008.
//

import Foundation

struct GalleryPhoto: Identifiable, Codable, Hashable {
    let id: UUID
    var imageURL: String
    var sortOrder: Int
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case imageURL = "image_url"
        case sortOrder = "sort_order"
        case createdAt = "created_at"
    }
}

/// Encodable payload for inserting a curated gallery photo.
struct GalleryPhotoInput: Encodable {
    let imageURL: String
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case imageURL = "image_url"
        case sortOrder = "sort_order"
    }
}

#if DEBUG
extension GalleryPhoto {
    static let preview = GalleryPhoto(
        id: UUID(),
        imageURL: "https://example.com/club.jpg",
        sortOrder: 0,
        createdAt: Date()
    )
}
#endif
