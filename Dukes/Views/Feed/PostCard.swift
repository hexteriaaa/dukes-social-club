//
//  PostCard.swift
//  Dukes
//
//  One post in the feed (and at the top of its detail screen): author, text,
//  photo, likes and replies, plus the delete / report / block menu.
//

import SwiftUI

struct PostCard: View {
    let post: FeedPost
    let viewerId: UUID?
    let viewerIsAdmin: Bool
    /// nil shows the full caption (detail screen).
    var captionLineLimit: Int? = 8
    /// Opens the post's detail screen; nil when already on it.
    var onOpen: (() -> Void)? = nil
    let onLike: () -> Void
    let onDelete: () -> Void
    let onReport: () -> Void
    let onBlock: () -> Void

    @State private var showPhoto = false

    private var isMine: Bool { post.authorId == viewerId }

    var body: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                header

                if let caption = post.trimmedBody {
                    Text(caption)
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textPrimary)
                        .lineLimit(captionLineLimit)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { onOpen?() }
                }

                if let imageURL = post.imageURL {
                    Button {
                        showPhoto = true
                    } label: {
                        FeedPhoto(urlString: imageURL)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo from \(post.displayName). Double-tap to view full screen.")
                }

                actions
            }
        }
        .fullScreenCover(isPresented: $showPhoto) {
            FullScreenPhotoView(urlString: post.imageURL ?? "") { showPhoto = false }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: DukesTheme.Spacing.sm) {
            AvatarView(urlString: post.authorPhotoURL, fallbackInitial: post.displayName, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(post.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DukesTheme.textPrimary)
                Text(post.createdAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
            Spacer()
            Menu {
                if isMine || viewerIsAdmin {
                    Button(role: .destructive, action: onDelete) {
                        Label(isMine ? "Delete Post" : "Remove Post", systemImage: "trash")
                    }
                }
                if !isMine {
                    Button(action: onReport) {
                        Label("Report Post", systemImage: "flag")
                    }
                    Button(role: .destructive, action: onBlock) {
                        Label("Block \(post.displayName)", systemImage: "hand.raised")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DukesTheme.textTertiary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Post options")
        }
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: DukesTheme.Spacing.lg) {
            Button(action: onLike) {
                HStack(spacing: DukesTheme.Spacing.xs) {
                    Image(systemName: post.likedByMe ? "heart.fill" : "heart")
                    Text("\(post.likeCount)")
                        .monospacedDigit()
                }
                .foregroundStyle(post.likedByMe ? DukesTheme.accent : DukesTheme.textSecondary)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(post.likedByMe ? "Unlike" : "Like")
            .accessibilityValue("\(post.likeCount) likes")

            Button {
                onOpen?()
            } label: {
                HStack(spacing: DukesTheme.Spacing.xs) {
                    Image(systemName: "bubble.left")
                    Text(post.commentCount == 1 ? "1 reply" : "\(post.commentCount) replies")
                }
                .foregroundStyle(DukesTheme.textSecondary)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .disabled(onOpen == nil)

            Spacer()
        }
        .font(.system(size: 14, weight: .medium))
        .buttonStyle(.plain)
    }
}

// MARK: - Photo

/// A post photo cropped to a consistent 4:5 frame in the feed; tapping it
/// opens the uncropped image full screen.
struct FeedPhoto: View {
    let urlString: String

    var body: some View {
        Color.clear
            .aspectRatio(4.0 / 5.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                if let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            placeholder(systemImage: "photo")
                        case .empty:
                            ZStack {
                                DukesTheme.surfaceElevated
                                ProgressView().tint(DukesTheme.textTertiary)
                            }
                        @unknown default:
                            placeholder(systemImage: "photo")
                        }
                    }
                } else {
                    placeholder(systemImage: "photo")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.control, style: .continuous))
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            DukesTheme.surfaceElevated
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .ultraLight))
                .foregroundStyle(DukesTheme.textTertiary)
        }
    }
}

/// The whole photo on black, tap anywhere or the close button to dismiss.
struct FullScreenPhotoView: View {
    let urlString: String
    let onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            if let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .empty:
                        ProgressView().tint(DukesTheme.accent)
                    default:
                        Image(systemName: "photo")
                            .font(.system(size: 44, weight: .ultraLight))
                            .foregroundStyle(DukesTheme.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(DukesTheme.Spacing.md)
                    .background(.black.opacity(0.4), in: Circle())
            }
            .accessibilityLabel("Close")
            .padding(DukesTheme.Spacing.md)
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        PostCard(
            post: .preview,
            viewerId: nil,
            viewerIsAdmin: false,
            onOpen: {},
            onLike: {},
            onDelete: {},
            onReport: {},
            onBlock: {}
        )
        .padding()
    }
    .dukesBackground()
}
#endif
