//
//  FeedPost.swift
//  Dukes
//
//  The member feed (migration 0011). Posts and replies are read through the
//  block-aware `feed_posts` / `post_comments_for` RPCs, which also supply each
//  author's name and photo — members can't read each other's profile rows
//  directly since 0007.
//

import Foundation

struct FeedPost: Identifiable, Codable, Hashable {
    let id: UUID
    let authorId: UUID
    var authorName: String
    var authorPhotoURL: String?
    var body: String?
    var imageURL: String?
    let createdAt: Date
    var likeCount: Int
    var commentCount: Int
    var likedByMe: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case authorId = "author_id"
        case authorName = "author_name"
        case authorPhotoURL = "author_photo_url"
        case body
        case imageURL = "image_url"
        case createdAt = "created_at"
        case likeCount = "like_count"
        case commentCount = "comment_count"
        case likedByMe = "liked_by_me"
    }

    var displayName: String {
        let trimmed = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dukes Member" : trimmed
    }

    /// The caption with surrounding whitespace removed, or nil for a photo-only post.
    var trimmedBody: String? {
        guard let body else { return nil }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct FeedComment: Identifiable, Codable, Hashable {
    let id: UUID
    let postId: UUID
    let authorId: UUID
    var authorName: String
    var authorPhotoURL: String?
    var body: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case postId = "post_id"
        case authorId = "author_id"
        case authorName = "author_name"
        case authorPhotoURL = "author_photo_url"
        case body
        case createdAt = "created_at"
    }

    var displayName: String {
        let trimmed = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Dukes Member" : trimmed
    }
}

// MARK: - Tolerant decoding
//
// Decoded by hand (in extensions, so the memberwise initialisers survive) so a
// column the database doesn't return degrades to a default instead of failing
// the whole feed — see the Profile decoder for the lockout this prevents.

extension FeedPost {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        authorId = try c.decode(UUID.self, forKey: .authorId)
        authorName = try c.decodeIfPresent(String.self, forKey: .authorName) ?? ""
        authorPhotoURL = try c.decodeIfPresent(String.self, forKey: .authorPhotoURL)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        likeCount = try c.decodeIfPresent(Int.self, forKey: .likeCount) ?? 0
        commentCount = try c.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
        likedByMe = try c.decodeIfPresent(Bool.self, forKey: .likedByMe) ?? false
    }
}

extension FeedComment {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        postId = try c.decode(UUID.self, forKey: .postId)
        authorId = try c.decode(UUID.self, forKey: .authorId)
        authorName = try c.decodeIfPresent(String.self, forKey: .authorName) ?? ""
        authorPhotoURL = try c.decodeIfPresent(String.self, forKey: .authorPhotoURL)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

// MARK: - Write payloads

struct NewPostInput: Encodable {
    let authorId: UUID
    let body: String?
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case authorId = "author_id"
        case body
        case imageURL = "image_url"
    }
}

struct NewCommentInput: Encodable {
    let postId: UUID
    let authorId: UUID
    let body: String

    enum CodingKeys: String, CodingKey {
        case postId = "post_id"
        case authorId = "author_id"
        case body
    }
}

struct PostLikeInput: Encodable {
    let postId: UUID
    let profileId: UUID

    enum CodingKeys: String, CodingKey {
        case postId = "post_id"
        case profileId = "profile_id"
    }
}

struct MemberBlockInput: Encodable {
    let blockerId: UUID
    let blockedId: UUID

    enum CodingKeys: String, CodingKey {
        case blockerId = "blocker_id"
        case blockedId = "blocked_id"
    }
}

/// What an admin sees of a reported post or reply.
struct ReportedFeedContent: Decodable {
    let body: String?
    let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case body
        case imageURL = "image_url"
    }
}

#if DEBUG
extension FeedPost {
    static let preview = FeedPost(
        id: UUID(),
        authorId: UUID(),
        authorName: "Alexander",
        authorPhotoURL: nil,
        body: "Great night at the rooftop — thank you all for coming out.",
        imageURL: nil,
        createdAt: Date().addingTimeInterval(-3600),
        likeCount: 4,
        commentCount: 2,
        likedByMe: true
    )
}

extension FeedComment {
    static let preview = FeedComment(
        id: UUID(),
        postId: UUID(),
        authorId: UUID(),
        authorName: "Bianca",
        authorPhotoURL: nil,
        body: "Best one yet.",
        createdAt: Date().addingTimeInterval(-600)
    )
}
#endif
