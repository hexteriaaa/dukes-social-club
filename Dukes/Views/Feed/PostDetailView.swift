//
//  PostDetailView.swift
//  Dukes
//
//  A post with its replies and a reply bar pinned above the keyboard.
//

import SwiftUI

struct PostDetailView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var vm: PostDetailViewModel
    /// Pushes like / reply-count changes back to the feed.
    let onChange: (FeedPost) -> Void
    /// The post was deleted from here.
    let onRemoved: (UUID) -> Void
    /// A member was blocked from here; the feed should reload.
    let onBlocked: () -> Void

    @State private var reportTarget: ReportTarget?
    @State private var blockTarget: BlockTarget?
    @State private var commentToDelete: FeedComment?
    @State private var confirmDeletePost = false
    @FocusState private var isReplyFocused: Bool

    init(
        post: FeedPost,
        onChange: @escaping (FeedPost) -> Void,
        onRemoved: @escaping (UUID) -> Void,
        onBlocked: @escaping () -> Void
    ) {
        _vm = State(initialValue: PostDetailViewModel(post: post))
        self.onChange = onChange
        self.onRemoved = onRemoved
        self.onBlocked = onBlocked
    }

    private var viewerId: UUID? { session.profile?.id }
    private var viewerIsAdmin: Bool { session.profile?.isAdmin == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                if vm.isUnavailable {
                    DukesEmptyView(
                        systemImage: "eye.slash",
                        message: "This post is no longer available."
                    )
                    .padding(.top, DukesTheme.Spacing.xxl)
                } else {
                    PostCard(
                        post: vm.post,
                        viewerId: viewerId,
                        viewerIsAdmin: viewerIsAdmin,
                        captionLineLimit: nil,
                        onOpen: nil,
                        onLike: {
                            guard let viewerId else { return }
                            Task { await vm.toggleLike(profileId: viewerId) }
                        },
                        onDelete: { confirmDeletePost = true },
                        onReport: { reportTarget = .post(vm.post) },
                        onBlock: { blockTarget = BlockTarget(id: vm.post.authorId, name: vm.post.displayName) }
                    )

                    if let error = vm.actionError {
                        Text(error)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                    }

                    replies
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .scrollDismissesKeyboard(.interactively)
        .dukesRefreshable { await vm.load() }
        .safeAreaInset(edge: .bottom) {
            if !vm.isUnavailable {
                replyBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Post")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .task { await vm.load() }
        .onChange(of: vm.post) { _, updated in onChange(updated) }
        .onChange(of: vm.isUnavailable) { _, gone in
            // Removed by an admin or hidden by a block since the feed loaded:
            // take it out of the feed too, so it can't be liked or opened again.
            if gone { onRemoved(vm.post.id) }
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(
                contentType: target.contentType,
                contentReference: target.reference.uuidString,
                contentLabel: target.label,
                reporterID: viewerId
            )
        }
        .confirmationDialog(
            "Delete this post?",
            isPresented: $confirmDeletePost,
            titleVisibility: .visible
        ) {
            Button("Delete Post", role: .destructive) {
                Task {
                    if await vm.deletePost() {
                        onRemoved(vm.post.id)
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The post and its replies will be removed for everyone.")
        }
        .confirmationDialog(
            "Delete this reply?",
            isPresented: Binding(
                get: { commentToDelete != nil },
                set: { if !$0 { commentToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: commentToDelete
        ) { comment in
            Button("Delete Reply", role: .destructive) {
                Task { await vm.deleteComment(comment) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Block \(blockTarget?.name ?? "this member")?",
            isPresented: Binding(
                get: { blockTarget != nil },
                set: { if !$0 { blockTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: blockTarget
        ) { target in
            Button("Block", role: .destructive) {
                guard let viewerId else { return }
                Task {
                    if await vm.block(memberId: target.id, blockerId: viewerId) {
                        onBlocked()
                        if target.id == vm.post.authorId { dismiss() }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You won't see each other's posts or replies. You can unblock them from their profile in Members.")
        }
    }

    // MARK: Replies

    @ViewBuilder
    private var replies: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
            Text("Replies").sectionHeaderStyle()

            switch vm.state {
            case .idle, .loading:
                ProgressView()
                    .tint(DukesTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DukesTheme.Spacing.lg)
            case .failed(let message):
                DukesErrorView(message: message) { Task { await vm.load() } }
            case .loaded, .unavailable:
                if vm.comments.isEmpty {
                    Text("No replies yet. Start the conversation.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .padding(.vertical, DukesTheme.Spacing.sm)
                } else {
                    ForEach(vm.comments) { comment in
                        CommentRow(
                            comment: comment,
                            canDelete: comment.authorId == viewerId
                                || vm.post.authorId == viewerId
                                || viewerIsAdmin,
                            isMine: comment.authorId == viewerId,
                            onDelete: { commentToDelete = comment },
                            onReport: { reportTarget = .comment(comment) },
                            onBlock: { blockTarget = BlockTarget(id: comment.authorId, name: comment.displayName) }
                        )
                        if comment.id != vm.comments.last?.id {
                            Divider().overlay(DukesTheme.hairline)
                        }
                    }
                }
            }
        }
        .padding(.bottom, DukesTheme.Spacing.lg)
    }

    // MARK: Reply bar

    private var replyBar: some View {
        HStack(alignment: .bottom, spacing: DukesTheme.Spacing.sm) {
            TextField("Write a reply…", text: $vm.draft, axis: .vertical)
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textPrimary)
                .tint(DukesTheme.accent)
                .lineLimit(1...5)
                .focused($isReplyFocused)
                .padding(.vertical, 10)
                .padding(.horizontal, DukesTheme.Spacing.md)
                .background(DukesTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous)
                        .strokeBorder(DukesTheme.border, lineWidth: 1)
                )

            Button {
                guard let viewerId else { return }
                Task {
                    if await vm.send(authorId: viewerId) {
                        isReplyFocused = false
                    }
                }
            } label: {
                ZStack {
                    if vm.isSending {
                        ProgressView().tint(DukesTheme.accent)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(vm.canSend ? DukesTheme.accent : DukesTheme.textTertiary)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .disabled(!vm.canSend)
            .accessibilityLabel("Send reply")
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.vertical, DukesTheme.Spacing.sm)
        .background(DukesTheme.background)
        .overlay(alignment: .top) {
            Divider().overlay(DukesTheme.hairline)
        }
    }
}

// MARK: - Reply row

private struct CommentRow: View {
    let comment: FeedComment
    let canDelete: Bool
    let isMine: Bool
    let onDelete: () -> Void
    let onReport: () -> Void
    let onBlock: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DukesTheme.Spacing.sm) {
            AvatarView(urlString: comment.authorPhotoURL, fallbackInitial: comment.displayName, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DukesTheme.Spacing.sm) {
                    Text(comment.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DukesTheme.textPrimary)
                    Text(comment.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                    Spacer()
                    if canDelete || !isMine {
                        Menu {
                            if canDelete {
                                Button(role: .destructive, action: onDelete) {
                                    Label("Delete Reply", systemImage: "trash")
                                }
                            }
                            if !isMine {
                                Button(action: onReport) {
                                    Label("Report Reply", systemImage: "flag")
                                }
                                Button(role: .destructive, action: onBlock) {
                                    Label("Block \(comment.displayName)", systemImage: "hand.raised")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DukesTheme.textTertiary)
                                .frame(width: 32, height: 28)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Reply options")
                    }
                }
                Text(comment.body)
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PostDetailView(post: .preview, onChange: { _ in }, onRemoved: { _ in }, onBlocked: {})
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
