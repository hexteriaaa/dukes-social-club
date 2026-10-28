//
//  FeedViewModel.swift
//  Dukes
//
//  Drives the feed on the Home tab: first page, infinite scroll, optimistic
//  likes, deletes, and blocking.
//

import Foundation
import Observation

@MainActor
@Observable
final class FeedViewModel {

    enum LoadState {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var posts: [FeedPost] = []
    private(set) var isLoadingMore = false
    private(set) var reachedEnd = false
    /// A non-blocking error from an action (like, delete, block, paging).
    var actionError: String?

    /// Posts with a like request in flight, so a double tap can't race itself.
    private var likesInFlight: Set<UUID> = []
    /// Bumped by every load; only the newest one writes its result.
    private var loadGeneration = 0

    func load() async {
        // Only a feed that hasn't loaded yet shows the spinner. A refresh
        // keeps what's on screen (the posts, or "No posts yet") until the new
        // page lands: swapping it for the spinner mid-pull could get the
        // pull cancelled, which then left the feed on the spinner.
        if !isLoaded { state = .loading }
        loadGeneration &+= 1
        let generation = loadGeneration
        do {
            let page = try await FeedService.shared.fetchFeed()
            // A newer load started meanwhile (a second pull, a block): its
            // result wins, even if this one finishes later.
            guard generation == loadGeneration else { return }
            posts = page
            reachedEnd = page.count < FeedService.pageSize
            actionError = nil
            state = .loaded
        } catch {
            guard generation == loadGeneration else { return }
            if isCancellation(error) {
                // The view went away mid-load; retry next time it appears.
                if !isLoaded { state = .idle }
                return
            }
            if posts.isEmpty {
                state = .failed(friendlyMessage(for: error))
            } else {
                actionError = friendlyMessage(for: error)
            }
        }
    }

    /// Call as each post appears; fetches the next page when the last one shows.
    func loadMoreIfNeeded(after post: FeedPost) async {
        guard case .loaded = state else { return }
        guard post.id == posts.last?.id, !isLoadingMore, !reachedEnd else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await FeedService.shared.fetchFeed(before: post.createdAt)
            // The cursor is millisecond-rounded, so the boundary post can repeat.
            let known = Set(posts.map(\.id))
            posts += page.filter { !known.contains($0.id) }
            reachedEnd = page.count < FeedService.pageSize
        } catch {
            if !isCancellation(error) {
                actionError = friendlyMessage(for: error)
            }
        }
    }

    func toggleLike(_ post: FeedPost, profileId: UUID) async {
        guard !likesInFlight.contains(post.id),
              let index = posts.firstIndex(where: { $0.id == post.id }) else { return }
        likesInFlight.insert(post.id)
        defer { likesInFlight.remove(post.id) }

        let liked = !posts[index].likedByMe
        apply(liked: liked, to: post.id)
        do {
            try await FeedService.shared.setLiked(liked, postId: post.id, profileId: profileId)
        } catch {
            apply(liked: !liked, to: post.id)
            actionError = friendlyMessage(for: error)
        }
    }

    func delete(_ post: FeedPost) async {
        do {
            try await FeedService.shared.deletePost(id: post.id, imageURL: post.imageURL)
            remove(postId: post.id)
        } catch {
            actionError = friendlyMessage(for: error)
        }
    }

    /// Block a member, then reload: their posts disappear and reply counts on
    /// everyone else's posts drop their replies too.
    func block(memberId: UUID, blockerId: UUID) async {
        do {
            try await FeedService.shared.block(memberId: memberId, by: blockerId)
            posts.removeAll { $0.authorId == memberId }
            await load()
        } catch {
            actionError = friendlyMessage(for: error)
        }
    }

    // MARK: Updates from the post detail screen

    func replace(_ post: FeedPost) {
        guard let index = posts.firstIndex(where: { $0.id == post.id }) else { return }
        posts[index] = post
    }

    func remove(postId: UUID) {
        posts.removeAll { $0.id == postId }
    }

    // MARK: Private

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    private func apply(liked: Bool, to postId: UUID) {
        guard let index = posts.firstIndex(where: { $0.id == postId }) else { return }
        guard posts[index].likedByMe != liked else { return }
        posts[index].likedByMe = liked
        posts[index].likeCount = max(0, posts[index].likeCount + (liked ? 1 : -1))
    }
}
