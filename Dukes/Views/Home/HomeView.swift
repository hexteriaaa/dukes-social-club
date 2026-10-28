//
//  HomeView.swift
//  Dukes
//
//  The club's front page: pinned announcements, then the member feed.
//  Gallery sits behind the top-left photo button, Profile behind the avatar.
//  Above them, dismissible notices: the free-trial reminder and the soft
//  prompt to turn on notifications. Tapped notifications for a post, Home,
//  My Profile or the Admin Panel open from here (NotificationRouter).
//

import SwiftUI

struct HomeView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(NotificationRouter.self) private var router: NotificationRouter?
    @State private var home = HomeViewModel()
    @State private var feed = FeedViewModel()
    @State private var path: [FeedPost] = []

    @State private var showProfile = false
    /// Admin screens pushed on the My Profile sheet (a tapped admin
    /// notification opens Admin Panel → Pending Requests or Reports).
    @State private var profileAdminPath: [AdminDestination] = []
    @State private var showGallery = false
    @State private var showComposer = false
    @State private var reportTarget: ReportTarget?
    @State private var blockTarget: BlockTarget?
    @State private var postToDelete: FeedPost?

    /// The New York day the trial banner was last dismissed ("2026-12-27").
    @AppStorage("dukes.home.trialBannerDismissedDay") private var trialBannerDismissedDay = ""
    @AppStorage("dukes.home.pushPromptDismissed") private var pushPromptDismissed = false

    private let push = PushService.shared
    private let priceService = MembershipPriceService.shared

    private var viewerId: UUID? { session.profile?.id }
    private var viewerIsAdmin: Bool { session.profile?.isAdmin == true }

    /// Days left when the member is in the last 7 days of a free trial
    /// (not paying, not complimentary) and hasn't dismissed it today.
    private var trialBannerDaysLeft: Int? {
        guard let profile = session.profile,
              !profile.hasComplimentaryAccess,
              !profile.hasPaidSubscription,
              let days = profile.trialDaysRemaining,
              days <= 7,
              trialBannerDismissedDay != ClubTime.dayString(Date())
        else { return nil }
        return days
    }

    private var showsPushPrompt: Bool {
        push.canAsk && !pushPromptDismissed
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                    notices
                    if !home.announcements.isEmpty {
                        announcements
                    }
                    composerPrompt
                    feedSection
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.bottom, DukesTheme.Spacing.xl)
            }
            .frame(maxWidth: .infinity)
            .dukesBackground()
            .navigationTitle("Home")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showGallery = true
                    } label: {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(DukesTheme.accent)
                    }
                    .accessibilityLabel("Gallery")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showProfile = true
                    } label: {
                        AvatarView(
                            urlString: session.profile?.photoURL,
                            fallbackInitial: session.profile?.firstName ?? "M",
                            size: 32
                        )
                    }
                    .accessibilityLabel("My Profile")
                }
            }
            .dukesRefreshable { await reloadAll() }
            .navigationDestination(for: FeedPost.self) { post in
                PostDetailView(
                    post: post,
                    onChange: { feed.replace($0) },
                    onRemoved: { feed.remove(postId: $0) },
                    onBlocked: { Task { await feed.load() } }
                )
            }
        }
        .sheet(isPresented: $showProfile, onDismiss: { profileAdminPath = [] }) {
            MyProfileView(adminPath: $profileAdminPath)
                .environment(session)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showGallery) {
            GalleryView()
                .environment(session)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showComposer) {
            NewPostView {
                Task { await feed.load() }
            }
            .environment(session)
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
            isPresented: Binding(
                get: { postToDelete != nil },
                set: { if !$0 { postToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: postToDelete
        ) { post in
            Button("Delete Post", role: .destructive) {
                Task { await feed.delete(post) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The post and its replies will be removed for everyone.")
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
                Task { await feed.block(memberId: target.id, blockerId: viewerId) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You won't see each other's posts or replies. You can unblock them from their profile in Members.")
        }
        // .task re-runs whenever Home reappears (tab switches, closing a
        // full-screen photo). Only load the first time, so paging and scroll
        // position survive; refresh is pull-to-refresh or an explicit action.
        .task {
            guard case .idle = feed.state else { return }
            await reloadAll()
        }
        // For the trial banner's "then $15 / month" (cached for the session).
        .task { await priceService.load() }
        .onAppear { handleNotification(router?.pending) }
        .onChange(of: router?.pending) { _, destination in handleNotification(destination) }
    }

    private func open(_ post: FeedPost) {
        // A quick double tap must not push the same post twice.
        guard path.last?.id != post.id else { return }
        path.append(post)
    }

    private func reloadAll() async {
        await home.load()
        await feed.load()
    }

    // MARK: Notices

    @ViewBuilder
    private var notices: some View {
        if let days = trialBannerDaysLeft {
            TrialEndingBanner(daysLeft: days, price: priceService.price?.longText) {
                withAnimation { trialBannerDismissedDay = ClubTime.dayString(Date()) }
            }
            .padding(.top, DukesTheme.Spacing.sm)
        }
        if showsPushPrompt {
            PushPromptCard(
                onEnable: { Task { await push.requestAuthorization() } },
                onDismiss: { withAnimation { pushPromptDismissed = true } }
            )
            .padding(.top, trialBannerDaysLeft == nil ? DukesTheme.Spacing.sm : 0)
        }
    }

    // MARK: Tapped notifications

    /// Opens what a tapped notification is about, when it belongs to Home: a
    /// post, Home itself, My Profile (membership news) or the Admin Panel.
    /// An event belongs to the Events tab, so Home only gets its sheets out
    /// of the way.
    private func handleNotification(_ destination: NotificationRouter.Destination?) {
        guard let destination, let router else { return }
        switch destination {
        case .event:
            dismissSheets()
        case .home:
            router.clear()
            dismissSheets()
            path = []
        case .post(let id):
            router.clear()
            dismissSheets()
            Task { await openPost(id) }
        case .membership:
            router.clear()
            presentProfile(adminPath: [])
        case .adminRequests:
            router.clear()
            presentProfile(adminPath: viewerIsAdmin ? [.hub, .requests] : [])
        case .adminReports:
            router.clear()
            presentProfile(adminPath: viewerIsAdmin ? [.hub, .reports] : [])
        }
    }

    private func dismissSheets() {
        showProfile = false
        showGallery = false
        showComposer = false
        reportTarget = nil
    }

    /// My Profile, optionally with Admin Panel screens pushed. If another
    /// sheet is up, it closes first so the profile can present.
    private func presentProfile(adminPath: [AdminDestination]) {
        profileAdminPath = adminPath
        guard !showProfile else { return }   // already open: the path moves
        let otherSheetOpen = showGallery || showComposer || reportTarget != nil
        showGallery = false
        showComposer = false
        reportTarget = nil
        path = []
        if otherSheetOpen {
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                showProfile = true
            }
        } else {
            showProfile = true
        }
    }

    /// A reply notification: open that post (from the feed if it's loaded,
    /// else fetched on its own).
    private func openPost(_ id: UUID) async {
        if let post = feed.posts.first(where: { $0.id == id }) {
            path = [post]
            return
        }
        do {
            if let post = try await FeedService.shared.fetchPost(id: id) {
                path = [post]
            } else {
                feed.actionError = "That post is no longer available."
            }
        } catch {
            if !isCancellation(error) {
                feed.actionError = friendlyMessage(for: error)
            }
        }
    }

    // MARK: Announcements (pinned)

    private var announcements: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Label("Announcements", systemImage: "pin")
                .labelStyle(.titleAndIcon)
                .sectionHeaderStyle()
            ForEach(home.announcements) { announcement in
                AnnouncementCard(announcement: announcement)
            }
        }
        .padding(.top, DukesTheme.Spacing.sm)
    }

    // MARK: Composer prompt

    private var composerPrompt: some View {
        Button {
            showComposer = true
        } label: {
            DukesCard {
                HStack(spacing: DukesTheme.Spacing.md) {
                    AvatarView(
                        urlString: session.profile?.photoURL,
                        fallbackInitial: session.profile?.firstName ?? "M",
                        size: 36
                    )
                    Text("Share something with the club…")
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textTertiary)
                    Spacer()
                    Image(systemName: "photo")
                        .font(.system(size: 17))
                        .foregroundStyle(DukesTheme.accent)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("New post")
    }

    // MARK: Feed

    @ViewBuilder
    private var feedSection: some View {
        switch feed.state {
        case .idle, .loading:
            DukesLoadingView().frame(height: 220)
        case .failed(let message):
            DukesErrorView(message: message) { Task { await feed.load() } }
                .padding(.vertical, DukesTheme.Spacing.lg)
        case .loaded:
            if let error = feed.actionError {
                Button {
                    feed.actionError = nil
                } label: {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            if feed.posts.isEmpty {
                DukesEmptyView(
                    systemImage: "bubble.left.and.text.bubble.right",
                    message: "No posts yet.\nBe the first to share something with the club."
                )
            } else {
                ForEach(feed.posts) { post in
                    PostCard(
                        post: post,
                        viewerId: viewerId,
                        viewerIsAdmin: viewerIsAdmin,
                        onOpen: { open(post) },
                        onLike: {
                            guard let viewerId else { return }
                            Task { await feed.toggleLike(post, profileId: viewerId) }
                        },
                        onDelete: { postToDelete = post },
                        onReport: { reportTarget = .post(post) },
                        onBlock: { blockTarget = BlockTarget(id: post.authorId, name: post.displayName) }
                    )
                    .onAppear {
                        Task { await feed.loadMoreIfNeeded(after: post) }
                    }
                }

                if feed.isLoadingMore {
                    ProgressView()
                        .tint(DukesTheme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DukesTheme.Spacing.md)
                }
            }
        }
    }
}

// MARK: - Cards

private struct AnnouncementCard: View {
    @Environment(\.openURL) private var openURL
    let announcement: Announcement

    var body: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                Text(announcement.title)
                    .font(.dukesHeadline())
                    .foregroundStyle(DukesTheme.textPrimary)
                if let body = announcement.body, !body.isEmpty {
                    Text(body)
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textSecondary)
                }
                if let link = announcement.link {
                    Button {
                        openURL(link)
                    } label: {
                        HStack(spacing: DukesTheme.Spacing.xs) {
                            Image(systemName: "link")
                            Text(link.host ?? "Open link")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
                Text(announcement.createdAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }
}

#if DEBUG
#Preview {
    HomeView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
        .environment(NotificationRouter())
}
#endif
