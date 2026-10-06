//
//  StorageService.swift
//  Dukes
//
//  Uploads images to Supabase Storage buckets and returns public URLs.
//

import Foundation
import Supabase

@MainActor
final class StorageService {
    static let shared = StorageService()

    private let client = SupabaseManager.shared
    private init() {}

    // MARK: Public API

    /// Upload an avatar for the given user. Stored under a folder named after the
    /// user's (lowercased) id so the avatars RLS policy can restrict writes to the owner.
    func uploadAvatar(data: Data, userID: UUID) async throws -> String {
        try await upload(
            data: data,
            bucket: "avatars",
            path: "\(userID.uuidString.lowercased())/avatar.jpg"
        )
    }

    /// Upload a partner image (admin only, enforced by RLS).
    func uploadPartnerImage(data: Data) async throws -> String {
        try await upload(
            data: data,
            bucket: "partner-images",
            path: "\(UUID().uuidString.lowercased()).jpg"
        )
    }

    /// Upload an event cover image (admin only).
    func uploadEventCover(data: Data, eventID: UUID) async throws -> String {
        try await upload(
            data: data,
            bucket: "event-photos",
            path: "\(eventID.uuidString.lowercased())/cover.jpg"
        )
    }

    /// Upload a past-event gallery photo (admin only).
    func uploadEventPhoto(data: Data, eventID: UUID) async throws -> String {
        try await upload(
            data: data,
            bucket: "event-photos",
            path: "\(eventID.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        )
    }

    /// Upload a curated club gallery photo (admin only, enforced by RLS).
    func uploadGalleryPhoto(data: Data) async throws -> String {
        try await upload(
            data: data,
            bucket: "gallery-photos",
            path: "\(UUID().uuidString.lowercased()).jpg"
        )
    }

    /// Upload a feed photo into the member's own folder. The post-images
    /// policy compares the folder name to the lowercase auth uid, and the
    /// posts insert policy only accepts URLs from that folder (0011).
    func uploadPostImage(data: Data, userID: UUID) async throws -> String {
        try await upload(
            data: data,
            bucket: "post-images",
            path: "\(userID.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        )
    }

    /// Best-effort removal of a post photo after its post is deleted, so a
    /// removed post's image doesn't stay reachable at its public URL. Owners
    /// and admins are allowed by the post-images policies (0011/0012).
    func removePostImage(urlString: String) async {
        guard let path = Self.objectPath(fromPublicURL: urlString, bucket: "post-images") else { return }
        _ = try? await client.storage.from("post-images").remove(paths: [path])
    }

    // A deleted member's uploads are removed server-side by the
    // `delete-account` Edge Function (see AccountService), not from the app.

    /// "…/storage/v1/object/public/<bucket>/<uid>/<file>.jpg?v=123" -> "<uid>/<file>.jpg"
    private static func objectPath(fromPublicURL urlString: String, bucket: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        let marker = "/object/public/\(bucket)/"
        guard let range = url.path.range(of: marker) else { return nil }
        let path = String(url.path[range.upperBound...])
        return path.isEmpty ? nil : path
    }

    // MARK: Private

    private func upload(data: Data, bucket: String, path: String) async throws -> String {
        try await client.storage
            .from(bucket)
            .upload(path, data: data, options: FileOptions(contentType: "image/jpeg", upsert: true))

        let publicURL = try client.storage.from(bucket).getPublicURL(path: path)

        // Cache-bust so a replaced image at a stable path refreshes immediately.
        var components = URLComponents(url: publicURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "v", value: String(Int(Date().timeIntervalSince1970)))]
        return (components?.url ?? publicURL).absoluteString
    }
}
