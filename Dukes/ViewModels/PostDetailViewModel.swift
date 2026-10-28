//
//  PostDetailViewModel.swift
//  Dukes
//
//  One post with its replies: loading, replying, likes, and moderation.
//

import Foundation
import Observation

@MainActor
@Observable
final class PostDetailViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
        /// Deleted, or hidden from this member by a block.
        case unavailable
    }

    private(set) var post: FeedPost
    private(set) var comments: [FeedComment] = []
    private(set) var state: LoadState = .idle
    private(set) var isSending = false
    private(set) var isLiking = false
    var draft = ""
    var actionError: String?

    static let replyLimit = 1000

    init(post: FeedPost) {
        self.post = post
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && draft.count <= Self.replyLimit
            && !isSending
    }

    var isUnavailable: Bool {
        if case .unavailable = state { return true }
        return false
    }

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    func load() async {
        // As on the feed: only a first load shows the spinner, so a pull on a
        // post with no replies keeps "No replies yet" on screen.
        if !isLoaded, !isUnavailable { state = .loading }
        do {
            guard let fresh = try await FeedService.shared.fetchPost(id: post.id) else {
                state = .unavailable
                return
            }
            let replies = try await FeedService.shared.fetchComments(postId: post.id)
            post = fresh
            comments = replies
            actionError = nil
            state = .loaded
        } catch {
            if isCancellation(error) {
                if !isLoaded, !isUnavailable { state = .idle }
                return
            }
            if comments.isEmpty {
                state = .failed(friendlyMessage(for: error))
            } else {
                actionError = friendlyMessage(for: error)
            }
        }
    }

    /// Returns true when the reply was posted.
    func send(authorId: UUID) async -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !text.isEmpty else { return false }
        isSending = true
        defer { isSending = false }
        do {
            try await FeedService.shared.addComment(postId: post.id, authorId: authorId, body: text)
            draft = ""
            await load()
            return true
        } catch {
            actionError = friendlyMessage(for: error)
            return false
        }
    }

    func toggleLike(profileId: UUID) async {
        guard !isLiking else { return }
        isLiking = true
        defer { isLiking = false }
        let liked = !post.likedByMe
        post.likedByMe = liked
        post.likeCount = max(0, post.likeCount + (liked ? 1 : -1))
        do {
            try await FeedService.shared.setLiked(liked, postId: post.id, profileId: profileId)
        } catch {
            post.likedByMe = !liked
            post.likeCount = max(0, post.likeCount + (liked ? -1 : 1))
            actionError = friendlyMessage(for: error)
        }
    }

    func deleteComment(_ comment: FeedComment) async {
        do {
            try await FeedService.shared.deleteComment(id: comment.id)
            comments.removeAll { $0.id == comment.id }
            post.commentCount = max(0, post.commentCount - 1)
        } catch {
            actionError = friendlyMessage(for: error)
        }
    }

    /// Returns true when the post was deleted.
    func deletePost() async -> Bool {
        do {
            try await FeedService.shared.deletePost(id: post.id, imageURL: post.imageURL)
            return true
        } catch {
            actionError = friendlyMessage(for: error)
            return false
        }
    }

    /// Returns true when the block was saved. Reloads so the blocked member's
    /// replies disappear (or the whole post, if they wrote it).
    func block(memberId: UUID, blockerId: UUID) async -> Bool {
        do {
            try await FeedService.shared.block(memberId: memberId, by: blockerId)
            await load()
            return true
        } catch {
            actionError = friendlyMessage(for: error)
            return false
        }
    }
}
