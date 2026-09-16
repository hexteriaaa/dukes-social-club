//
//  HomeView.swift
//  Dukes
//
//  The club's front page: a rotating hero gallery, announcements (primary),
//  and compact teasers for the next event and newest partner.
//

import SwiftUI

struct HomeView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var vm = HomeViewModel()
    @State private var showProfile = false
    @State private var showGallery = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xl) {
                    greeting

                    switch vm.state {
                    case .idle, .loading:
                        DukesLoadingView().frame(height: 260)
                    case .failed(let message):
                        DukesErrorView(message: message) { Task { await vm.load() } }
                            .frame(height: 260)
                    case .loaded:
                        content
                    }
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
                }
            }
            .refreshable { await vm.load() }
        }
        .sheet(isPresented: $showProfile) {
            MyProfileView()
                .environment(session)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showGallery) {
            GalleryView()
                .environment(session)
                .presentationDragIndicator(.visible)
        }
        .task { await vm.load() }
    }

    // MARK: Sections

    private var greeting: some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            Text("Welcome").sectionHeaderStyle()
            Text(session.profile?.firstName ?? "Member")
                .font(.dukesTitle())
                .foregroundStyle(DukesTheme.textPrimary)
        }
        .padding(.top, DukesTheme.Spacing.sm)
    }

    @ViewBuilder
    private var content: some View {
        // Announcements — the primary Home content.
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
            Text("Announcements").sectionHeaderStyle()
            if vm.announcements.isEmpty {
                DukesEmptyView(systemImage: "megaphone", message: "Nothing new to share right now.")
            } else {
                ForEach(vm.announcements) { announcement in
                    AnnouncementCard(announcement: announcement)
                }
            }
        }

        if let event = vm.nextEvent {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                Text("Next Event").sectionHeaderStyle()
                CompactRow(
                    title: event.title,
                    subtitle: event.startsAt.formatted(date: .abbreviated, time: .shortened),
                    systemImage: "calendar"
                )
            }
        }

        if let partner = vm.newestPartner {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                Text("Newest Partner").sectionHeaderStyle()
                CompactRow(
                    title: partner.name,
                    subtitle: partner.category ?? "Partner",
                    systemImage: "sparkles"
                )
            }
        }
    }
}

// MARK: - Cards

private struct AnnouncementCard: View {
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
                Text(announcement.createdAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }
}

private struct CompactRow: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        DukesCard {
            HStack(spacing: DukesTheme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(DukesTheme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.dukesHeadline())
                        .foregroundStyle(DukesTheme.textPrimary)
                    Text(subtitle)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textSecondary)
                }
                Spacer()
            }
        }
    }
}

#if DEBUG
#Preview {
    HomeView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
