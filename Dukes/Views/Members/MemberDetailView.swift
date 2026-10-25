//
//  MemberDetailView.swift
//  Dukes
//
//  A member's public profile — exactly what the directory is allowed to show.
//  Fields the member has hidden arrive as nil from `directory_members()` and
//  are simply absent here (no "Hidden" placeholder — that's only on your own
//  profile screen).
//
//  Admins viewing someone else also get, in the toolbar menu: Edit Member
//  Number, Edit Member Since, and — for members who aren't admins — Edit
//  Free Trial, Make / Remove Complimentary, and Remove Member. Those read the
//  member's full profile row, which only admins are allowed to do.
//

import SwiftUI

struct MemberDetailView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    /// The member as shown; admin edits (number, year) update it in place.
    @State private var member: DirectoryMember
    /// Called after an admin changes or removes this member, so the list
    /// behind can refresh.
    private let onChanged: (() -> Void)?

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
    /// Inline error for the admin actions run from this screen.
    @State private var adminError: String?
    @State private var adminSheet: AdminSheet?
    @State private var showRemoveConfirm = false
    @State private var isRemoving = false

    private let priceService = MembershipPriceService.shared

    /// The admin edit sheets this screen opens.
    private enum AdminSheet: String, Identifiable {
        case memberNumber, memberSince, freeTrial
        var id: String { rawValue }
    }

    init(member: DirectoryMember, onChanged: (() -> Void)? = nil) {
        _member = State(initialValue: member)
        self.onChanged = onChanged
    }

    private var isYou: Bool { member.id == session.profile?.id }

    /// An admin looking at someone else: number and joining year.
    private var canAdminister: Bool {
        session.profile?.isAdmin == true && !isYou
    }

    /// Membership terms and removal are meaningless for another admin
    /// (admins never pay, and can't be removed).
    private var canManageComp: Bool {
        canAdminister && memberProfile?.isAdmin == false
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

                if canManageComp, let memberProfile {
                    adminStanding(memberProfile)
                }

                if isRemoving {
                    ProgressView().tint(DukesTheme.accent)
                }

                if let adminError {
                    Text(adminError)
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
                        if canAdminister {
                            adminMenuItems
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(DukesTheme.accent)
                    }
                    .disabled(isRemoving)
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
        .sheet(item: $adminSheet) { sheet in
            adminSheetView(sheet)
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
        .confirmationDialog(
            "Remove \(member.displayName) from Dukes?",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove Member", role: .destructive) {
                Task { await removeMember() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeConfirmMessage)
        }
        .task {
            guard !isYou else { return }
            isBlocked = (try? await FeedService.shared.fetchBlockedIDs().contains(member.id)) ?? false
        }
        .task { await loadMembershipTerms() }
    }

    // MARK: Admin menu

    @ViewBuilder
    private var adminMenuItems: some View {
        Divider()
        Button {
            adminSheet = .memberNumber
        } label: {
            Label("Edit Member Number", systemImage: "number")
        }
        Button {
            adminSheet = .memberSince
        } label: {
            Label("Edit Member Since", systemImage: "calendar")
        }
        if canManageComp, let memberProfile {
            Button {
                adminSheet = .freeTrial
            } label: {
                Label("Edit Free Trial", systemImage: "clock")
            }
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
            Divider()
            Button(role: .destructive) {
                showRemoveConfirm = true
            } label: {
                Label("Remove Member", systemImage: "person.badge.minus")
            }
        }
    }

    @ViewBuilder
    private func adminSheetView(_ sheet: AdminSheet) -> some View {
        switch sheet {
        case .memberNumber:
            MemberNumberSheet(memberName: member.displayName, currentNumber: member.memberNumber) { number in
                try await AdminService.shared.setMemberNumber(member.id, number: number)
                member.memberNumber = number
                await refreshMemberProfile()
                onChanged?()
            }
        case .memberSince:
            // The raw club-set year once the profile row is loaded (blank
            // when unset); until then, the year the directory shows.
            MemberSinceSheet(memberName: member.displayName,
                             currentYear: memberProfile.map { $0.memberSinceYear } ?? member.memberSinceYear) { year in
                try await AdminService.shared.setMemberSinceYear(member.id, year: year)
                member.memberSinceYear = year ?? Int(member.createdAt.formatted(.dateTime.year()))
                await refreshMemberProfile()
                onChanged?()
            }
        case .freeTrial:
            TrialEndSheet(
                subject: member.displayName,
                currentEnd: memberProfile?.trialEndsAt,
                canEndTrial: memberProfile?.isOnTrial == true
            ) { end in
                try await AdminService.shared.setTrialEnd([member.id], trialEnd: end)
                await refreshMemberProfile()
                onChanged?()
            }
        }
    }

    /// Admin-only lines about the member's terms: complimentary (and still
    /// billed?), or a free trial and when it ends.
    @ViewBuilder
    private func adminStanding(_ profile: Profile) -> some View {
        if profile.membershipComped {
            Label(
                profile.isBeingBilled
                    ? "\(member.displayName) is complimentary but still has a Stripe subscription, which keeps charging them until it's canceled."
                    : "\(member.displayName) is a complimentary member.",
                systemImage: "gift"
            )
            .font(.dukesCaption())
            .foregroundStyle(DukesTheme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if profile.isOnTrial, let end = profile.trialEndsAt {
            Label("On a free trial until \(ClubTime.longDate(end)).", systemImage: "clock")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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

    private var removeConfirmMessage: String {
        let name = member.displayName
        let billing = memberProfile?.hasLiveSubscription == true
            ? " Their subscription is canceled, so they won't be charged again."
            : ""
        return "\(name) loses access to the club right away and leaves the directory, and their posts leave the feed.\(billing) Their account isn't deleted."
    }

    /// Admins only: fetch the member's row (comp flag, subscription status)
    /// and the price for the confirmation wording.
    private func loadMembershipTerms() async {
        guard session.profile?.isAdmin == true, !isYou else { return }
        memberProfile = try? await ProfileService.shared.fetchProfile(id: member.id)
        await priceService.load()
    }

    /// Re-read the member's row after an admin change.
    private func refreshMemberProfile() async {
        if let refreshed = try? await ProfileService.shared.fetchProfile(id: member.id) {
            memberProfile = refreshed
        }
    }

    private func setComped(_ comped: Bool) async {
        guard !isUpdatingComp else { return }
        isUpdatingComp = true
        adminError = nil
        defer { isUpdatingComp = false }
        do {
            try await AdminService.shared.setMembershipTerms(member.id, comped: comped)
            // Re-read so the menu reflects what the database now holds.
            if let refreshed = try? await ProfileService.shared.fetchProfile(id: member.id) {
                memberProfile = refreshed
            } else {
                memberProfile?.membershipComped = comped
            }
            onChanged?()
        } catch {
            adminError = friendlyMessage(for: error)
        }
    }

    /// End their membership through the admin-remove-member Edge Function
    /// (cancels Stripe billing first), then leave this screen: they're no
    /// longer in the directory.
    private func removeMember() async {
        guard !isRemoving else { return }
        isRemoving = true
        adminError = nil
        defer { isRemoving = false }
        do {
            try await AdminService.shared.removeMember(member.id)
            onChanged?()
            dismiss()
        } catch {
            adminError = friendlyMessage(for: error)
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
