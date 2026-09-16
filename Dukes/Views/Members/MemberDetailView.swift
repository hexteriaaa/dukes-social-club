//
//  MemberDetailView.swift
//  Dukes
//
//  A member's public profile — exactly what the directory is allowed to show.
//  Fields the member has hidden arrive as nil from `directory_members()` and
//  are simply absent here (no "Hidden" placeholder — that's only on your own
//  profile screen).
//

import SwiftUI

struct MemberDetailView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL

    let member: DirectoryMember

    @State private var showReport = false
    @State private var isBlocked = false
    @State private var showBlockConfirm = false
    @State private var isUpdatingBlock = false
    @State private var blockError: String?

    private var isYou: Bool { member.id == session.profile?.id }

    var body: some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.lg) {
                header

                if let bio = member.bio, !bio.trimmingCharacters(in: .whitespaces).isEmpty {
                    DukesCard {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                            Text("About").sectionHeaderStyle()
                            Text(bio)
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                if hasDetails {
                    DukesCard {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                            if let occupation = member.occupation {
                                detailRow(label: "Occupation", value: occupation)
                            }
                            if let neighborhood = member.neighborhood {
                                detailRow(label: "Neighborhood", value: neighborhood)
                            }
                            if let handle = member.instagramHandle {
                                instagramRow(handle)
                            }
                            if !member.interests.isEmpty {
                                VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                                    Text("Interests").sectionHeaderStyle()
                                    FlowChips(items: member.interests)
                                }
                            }
                        }
                    }
                }

                if isBlocked {
                    Label("You've blocked \(member.displayName). Neither of you sees the other's posts or replies.", systemImage: "hand.raised")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let blockError {
                    Text(blockError)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.error)
                }

                if isYou {
                    Text("This is how other members see you. Edit what's shared from My Profile.")
                        .font(.dukesCaption())
                        .multilineTextAlignment(.center)
                        .foregroundStyle(DukesTheme.textTertiary)
                        .padding(.horizontal, DukesTheme.Spacing.md)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.bottom, DukesTheme.Spacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle(member.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !isYou {
                    Menu {
                        Button {
                            showReport = true
                        } label: {
                            Label("Report Member", systemImage: "flag")
                        }
                        if isBlocked {
                            Button {
                                Task { await setBlocked(false) }
                            } label: {
                                Label("Unblock Member", systemImage: "hand.raised.slash")
                            }
                        } else {
                            Button(role: .destructive) {
                                showBlockConfirm = true
                            } label: {
                                Label("Block Member", systemImage: "hand.raised")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(DukesTheme.accent)
                    }
                }
            }
        }
        .sheet(isPresented: $showReport) {
            ReportSheet(
                contentType: "profile",
                contentReference: member.id.uuidString,
                contentLabel: "this member",
                reporterID: session.profile?.id
            )
        }
        .confirmationDialog(
            "Block \(member.displayName)?",
            isPresented: $showBlockConfirm,
            titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) {
                Task { await setBlocked(true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't see each other's posts or replies. You can unblock them here at any time.")
        }
        .task {
            guard !isYou else { return }
            isBlocked = (try? await FeedService.shared.fetchBlockedIDs().contains(member.id)) ?? false
        }
    }

    private func setBlocked(_ blocked: Bool) async {
        guard let me = session.profile?.id, !isUpdatingBlock else { return }
        isUpdatingBlock = true
        blockError = nil
        defer { isUpdatingBlock = false }
        do {
            if blocked {
                try await FeedService.shared.block(memberId: member.id, by: me)
            } else {
                try await FeedService.shared.unblock(memberId: member.id, by: me)
            }
            isBlocked = blocked
        } catch {
            blockError = friendlyMessage(for: error)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: DukesTheme.Spacing.md) {
            AvatarView(
                urlString: member.photoURL,
                fallbackInitial: member.displayName,
                size: 104
            )
            VStack(spacing: DukesTheme.Spacing.xs) {
                Text(member.displayName)
                    .font(.dukesTitle())
                    .foregroundStyle(DukesTheme.textPrimary)
                if let number = member.formattedMemberNumber {
                    Text(number)
                        .font(.dukesCaption())
                        .tracking(1.5)
                        .foregroundStyle(DukesTheme.accent)
                }
                Text("Member since \(member.memberSinceYear)")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
        .padding(.top, DukesTheme.Spacing.lg)
    }

    // MARK: Detail rows

    private var hasDetails: Bool {
        member.occupation != nil
            || member.neighborhood != nil
            || member.instagramHandle != nil
            || !member.interests.isEmpty
    }

    private func detailRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            Text(label).sectionHeaderStyle()
            Text(value)
                .font(.dukesBody())
                .foregroundStyle(DukesTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func instagramRow(_ handle: String) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            Text("Instagram").sectionHeaderStyle()
            Button {
                if let url = member.instagramURL { openURL(url) }
            } label: {
                HStack(spacing: DukesTheme.Spacing.xs) {
                    Text("@\(handle)")
                        .font(.dukesBody())
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(DukesTheme.accent)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        MemberDetailView(member: .preview)
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
