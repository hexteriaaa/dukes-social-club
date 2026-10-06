//
//  MemberDetailView.swift
//  Dukes
//
//  A member's public profile — exactly what the directory is allowed to show.
//  Fields the member has hidden arrive as nil from `directory_members()` and
//  are simply absent here (no "Hidden" placeholder — that's only on your own
//  profile screen).
//
//  Admins also get Make / Remove Complimentary in the toolbar menu. That reads
//  the member's full profile row, which only admins are allowed to do.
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

    /// The member's full profile row; loaded only when an admin is viewing.
    @State private var memberProfile: Profile?
    @State private var showCompConfirm = false
    /// The value the open confirmation will set (true = make complimentary).
    @State private var pendingComped = false
    @State private var isUpdatingComp = false
    @State private var compError: String?

    private let priceService = MembershipPriceService.shared

    private var isYou: Bool { member.id == session.profile?.id }

    /// Complimentary is meaningless for another admin (admins never pay).
    private var canManageComp: Bool {
        session.profile?.isAdmin == true && !isYou && memberProfile?.isAdmin == false
    }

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

                if canManageComp, let memberProfile, memberProfile.membershipComped {
                    Label(
                        memberProfile.isBeingBilled
                            ? "\(member.displayName) is complimentary but still has a Stripe subscription, which keeps charging them until it's canceled."
                            : "\(member.displayName) is a complimentary member.",
                        systemImage: "gift"
                    )
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let compError {
                    Text(compError)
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
                        if canManageComp, let memberProfile {
                            Divider()
                            if memberProfile.membershipComped {
                                Button {
                                    pendingComped = false
                                    showCompConfirm = true
                                } label: {
                                    Label("Remove Complimentary", systemImage: "creditcard")
                                }
                                .disabled(isUpdatingComp)
                            } else {
                                Button {
                                    pendingComped = true
                                    showCompConfirm = true
                                } label: {
                                    Label("Make Complimentary", systemImage: "gift")
                                }
                                .disabled(isUpdatingComp)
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
        .confirmationDialog(
            pendingComped
                ? "Make \(member.displayName) complimentary?"
                : "Remove complimentary membership for \(member.displayName)?",
            isPresented: $showCompConfirm,
            titleVisibility: .visible
        ) {
            Button(pendingComped ? "Make Complimentary" : "Remove Complimentary",
                   role: pendingComped ? nil : .destructive) {
                let comped = pendingComped
                Task { await setComped(comped) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(compConfirmMessage)
        }
        .task {
            guard !isYou else { return }
            isBlocked = (try? await FeedService.shared.fetchBlockedIDs().contains(member.id)) ?? false
        }
        .task { await loadMembershipTerms() }
    }

    // MARK: Complimentary membership (admin)

    private var compConfirmMessage: String {
        let name = member.displayName
        let price = priceService.price?.longText ?? "the membership price"
        if pendingComped {
            if memberProfile?.isBeingBilled == true {
                return "\(name) is paying \(price) through Stripe. Making them complimentary does not cancel that subscription — they’ll keep being charged until they cancel it in My Profile → Manage Membership, or you cancel it in the Stripe Dashboard."
            }
            return "\(name) will have a free membership and will never be asked to pay."
        }
        return "\(name) will be asked to pay \(price) next time they open the app, unless they have an active subscription or free trial."
    }

    /// Admins only: fetch the member's row (comp flag, subscription status)
    /// and the price for the confirmation wording.
    private func loadMembershipTerms() async {
        guard session.profile?.isAdmin == true, !isYou else { return }
        memberProfile = try? await ProfileService.shared.fetchProfile(id: member.id)
        await priceService.load()
    }

    private func setComped(_ comped: Bool) async {
        guard !isUpdatingComp else { return }
        isUpdatingComp = true
        compError = nil
        defer { isUpdatingComp = false }
        do {
            try await AdminService.shared.setMembershipTerms(member.id, comped: comped)
            // Re-read so the menu reflects what the database now holds.
            if let refreshed = try? await ProfileService.shared.fetchProfile(id: member.id) {
                memberProfile = refreshed
            } else {
                memberProfile?.membershipComped = comped
            }
        } catch {
            compError = friendlyMessage(for: error)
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
                Text("Member since \(member.memberSinceText)")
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
