//
//  GalleryService.swift
//  Dukes
//
//  Aggregates the club's imagery (curated gallery photos + event photos +
//  event covers) for the Gallery tab, and backs the admin gallery screen.
//

import Foundation
import Supabase

@MainActor
final class GalleryService {
    static let shared = GalleryService()

    private let client = SupabaseManager.shared
    private init() {}

    /// All gallery image URLs, de-duplicated: the admin's curated club photos
    /// first, then past-event photos, then event covers.
    func fetchImages(limit: Int = 100) async throws -> [String] {
        let curated = try await fetchGalleryPhotos()

        let photos: [EventPhoto] = try await client
            .from("event_photos")
            .select()
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value

        let events: [Event] = try await client
            .from("events")
            .select()
            .order("starts_at", ascending: false)
            .limit(limit)
            .execute()
            .value

        var urls = curated.map(\.imageURL)
        urls += photos.map(\.imageURL)
        urls += events.compactMap(\.coverImageURL).filter { !$0.isEmpty }

        var seen = Set<String>()
        return urls.filter { seen.insert($0).inserted }
    }

    // MARK: Curated club photos (admin-managed)

    /// The curated club photos, in the order the admin arranged them.
    func fetchGalleryPhotos() async throws -> [GalleryPhoto] {
        try await client
            .from("gallery_photos")
            .select()
            .order("sort_order", ascending: true)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    @discardableResult
    func addGalleryPhoto(imageURL: String, sortOrder: Int = 0) async throws -> GalleryPhoto {
        try await client
            .from("gallery_photos")
            .insert(GalleryPhotoInput(imageURL: imageURL, sortOrder: sortOrder))
            .select()
            .single()
            .execute()
            .value
    }

    func deleteGalleryPhoto(id: UUID) async throws {
        try await client
            .from("gallery_photos")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}
