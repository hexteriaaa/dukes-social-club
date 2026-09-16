//
//  FeedService.swift
//  Dukes
//
//  Reads and writes the member feed: posts, replies, likes, and blocks.
//  Reads go through SECURITY DEFINER RPCs that hide blocked members' content
//  in both directions; writes are plain inserts guarded by RLS (0011).
//

import Foundation
import Supabase

@MainActor
final class FeedService {
    static let shared = FeedService()

    static let pageSize = 20

    private let client = SupabaseManager.shared
    private init() {}

    // MARK: Posts

    /// Newest posts first. Pass `before` (the oldest loaded post's date) to page.
    func fetchFeed(before: Date? = nil) async throws -> [FeedPost] {
        try await client
            .rpc("feed_posts", params: FeedParams(
                beforeTs: before.map(Self.timestamp),
                pageSize: Self.pageSize,
                targetPost: nil
            ))
            .execute()
            .value
    }

    /// One post in feed shape, or nil if it's gone or hidden by a block.
    func fetchPost(id: UUID) async throws -> FeedPost? {
        let rows: [FeedPost] = try await client
            .rpc("feed_posts", params: FeedParams(
                beforeTs: nil,
                pageSize: 1,
                targetPost: id.uuidString
            ))
            .execute()
            .value
        return rows.first
    }

    func createPost(authorId: UUID, body: String?, imageURL: String?) async throws {
        try await client
            .from("posts")
            .insert(NewPostInput(authorId: authorId, body: body, imageURL: imageURL))
            .execute()
    }

    /// Deletes the post (replies and likes cascade), then its photo. The row
    /// goes first so a failed delete never leaves a live post without its image.
    func deletePost(id: UUID, imageURL: String?) async throws {
        try await client
            .from("posts")
            .delete()
            .eq("id", value: id)
            .execute()
        if let imageURL {
            await StorageService.shared.removePostImage(urlString: imageURL)
        }
    }

    func setLiked(_ liked: Bool, postId: UUID, profileId: UUID) async throws {
        if liked {
            // Ignore duplicates so a double tap can't surface a key-conflict error.
            try await client
                .from("post_likes")
                .upsert(PostLikeInput(postId: postId, profileId: profileId),
                        onConflict: "post_id,profile_id",
                        ignoreDuplicates: true)
                .execute()
        } else {
            try await client
                .from("post_likes")
                .delete()
                .eq("post_id", value: postId)
                .eq("profile_id", value: profileId)
                .execute()
        }
    }

    // MARK: Replies

    func fetchComments(postId: UUID) async throws -> [FeedComment] {
        try await client
            .rpc("post_comments_for", params: ["target_post": postId.uuidString])
            .execute()
            .value
    }

    func addComment(postId: UUID, authorId: UUID, body: String) async throws {
        try await client
            .from("post_comments")
            .insert(NewCommentInput(postId: postId, authorId: authorId, body: body))
            .execute()
    }

    func deleteComment(id: UUID) async throws {
        try await client
            .from("post_comments")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: Blocking

    /// IDs of members the signed-in member has blocked (RLS returns only own rows).
    func fetchBlockedIDs() async throws -> Set<UUID> {
        struct Row: Decodable {
            let blockedId: UUID
            enum CodingKeys: String, CodingKey { case blockedId = "blocked_id" }
        }
        let rows: [Row] = try await client
            .from("member_blocks")
            .select("blocked_id")
            .execute()
            .value
        return Set(rows.map(\.blockedId))
    }

    func block(memberId: UUID, by blockerId: UUID) async throws {
        try await client
            .from("member_blocks")
            .upsert(MemberBlockInput(blockerId: blockerId, blockedId: memberId),
                    onConflict: "blocker_id,blocked_id",
                    ignoreDuplicates: true)
            .execute()
    }

    func unblock(memberId: UUID, by blockerId: UUID) async throws {
        try await client
            .from("member_blocks")
            .delete()
            .eq("blocker_id", value: blockerId)
            .eq("blocked_id", value: memberId)
            .execute()
    }

    // MARK: Admin moderation

    /// The reported post (`kind == "post"`) or reply (`"comment"`), or nil if
    /// it has already been removed. Admin-only: RLS limits these reads to the
    /// author and admins.
    func fetchReportedContent(kind: String, id: UUID) async throws -> ReportedFeedContent? {
        let table = kind == "post" ? "posts" : "post_comments"
        let columns = kind == "post" ? "body,image_url" : "body"
        let rows: [ReportedFeedContent] = try await client
            .from(table)
            .select(columns)
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func removeReportedContent(kind: String, id: UUID, imageURL: String?) async throws {
        if kind == "post" {
            try await deletePost(id: id, imageURL: imageURL)
        } else {
            try await deleteComment(id: id)
        }
    }

    // MARK: Private

    private struct FeedParams: Encodable {
        let beforeTs: String?
        let pageSize: Int
        let targetPost: String?

        enum CodingKeys: String, CodingKey {
            case beforeTs = "before_ts"
            case pageSize = "page_size"
            case targetPost = "target_post"
        }
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}
