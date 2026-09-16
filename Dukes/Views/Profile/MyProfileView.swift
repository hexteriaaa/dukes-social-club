//
//  MyProfileView.swift
//  Dukes
//
//  Shows the signed-in member's profile with an entry point to edit it.
//

import SwiftUI

struct MyProfileView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var isEditing = false
    @State private var isSigningOut = false
    @State private var showResetConfirm = false
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var isLoadingPortal = false
    @State private var portalError: String?
    @State private var showGuidelines = false
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack {
            Group {
                if let profile = session.profile {
                    content(profile)
                } else {
                    DukesLoadingView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("My Profile")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if session.profile != nil {
                        Button("Edit") { isEditing = true }
                            .foregroundStyle(DukesTheme.accent)
                    }
                }
            }
            .sheet(isPresented: $isEditing) {
                if let profile = session.profile {
                    EditProfileView(profile: profile)
                }
            }
        }
    }

    private func content(_ profile: Profile) -> some View {
        ScrollView {
            VStack(spacing: DukesTheme.Spacing.lg) {
                // Header
                VStack(spacing: DukesTheme.Spacing.md) {
                    AvatarView(
                        urlString: profile.photoURL,
                        fallbackInitial: profile.firstName,
                        size: 104
                    )
                    VStack(spacing: DukesTheme.Spacing.xs) {
                        Text(profile.firstName)
                            .font(.dukesTitle())
                            .foregroundStyle(DukesTheme.textPrimary)
                        if let number = profile.formattedMemberNumber {
                            Text(number)
                                .font(.dukesCaption())
                                .tracking(1.5)
                                .foregroundStyle(DukesTheme.accent)
                        }
                    }
                }
                .padding(.top, DukesTheme.Spacing.lg)

                // Bio
                if let bio = profile.bio, !bio.isEmpty {
                    DukesCard {
                        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                            Text("About").sectionHeaderStyle()
                            Text(bio)
                                .font(.dukesBody())
                                .foregroundStyle(DukesTheme.textPrimary)
                        }
                    }
                }

                // Details
                DukesCard {
                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                        detailRow(label: "Occupation", value: profile.occupation, shown: profile.showOccupation)
                        detailRow(label: "Neighborhood", value: profile.neighborhood, shown: profile.showNeighborhood)
                        detailRow(label: "Instagram", value: profile.instagram.map { "@\($0)" }, shown: profile.showInstagram)
                        interestsRow(profile.interests)
                    }
                }

                membershipSection(profile)

                aboutSection

                // Admin-only tools (this screen lives under the "More" tab)
                if profile.isAdmin {
                    adminSection
                }

                // Sign out
                Button {
                    Task {
                        isSigningOut = true
                        try? await session.signOut()
                        isSigningOut = false
                    }
                } label: {
                    Text("Sign Out")
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.error)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DukesTheme.Spacing.sm)
                }
                .disabled(isSigningOut)
                .padding(.top, DukesTheme.Spacing.sm)

                accountManagement
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.bottom, DukesTheme.Spacing.xl)
        }
    }

    // MARK: About

    /// Guidelines, privacy policy, and contact stay reachable after onboarding
    /// (App Review checks that members can find these at any time).
    private var aboutSection: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("About").sectionHeaderStyle()

                aboutRow("Community Guidelines", systemImage: "text.book.closed") {
                    showGuidelines = true
                }
                Divider().overlay(DukesTheme.hairline)
                aboutRow("Privacy Policy", systemImage: "lock.shield") {
                    showPrivacy = true
                }
                Divider().overlay(DukesTheme.hairline)
                aboutRow("Contact Dukes", systemImage: "envelope", trailingSystemImage: "arrow.up.right") {
                    if let url = URL(string: "mailto:dukessocialclub@gmail.com") {
                        openURL(url)
                    }
                }
            }
        }
        .sheet(isPresented: $showGuidelines) {
            CommunityGuidelinesSheet()
        }
        .sheet(isPresented: $showPrivacy) {
            PrivacyPolicyView()
        }
    }

    private func aboutRow(
        _ title: String,
        systemImage: String,
        trailingSystemImage: String = "chevron.right",
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DukesTheme.Spacing.sm) {
                Image(systemName: systemImage)
                    .frame(width: 22)
                Text(title)
                Spacer()
                Image(systemName: trailingSystemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DukesTheme.textTertiary)
            }
            .font(.dukesBody())
            .foregroundStyle(DukesTheme.textPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Membership

    private func membershipSection(_ profile: Profile) -> some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("Membership").sectionHeaderStyle()
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dukes Membership")
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                        Text(membershipTerms(profile))
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                    Spacer()
                    membershipStatusPill(profile)
                }

                if showsPortalButton(profile) {
                    Button {
                        Task { await openPortal() }
                    } label: {
                        HStack(spacing: DukesTheme.Spacing.sm) {
                            if isLoadingPortal {
                                ProgressView().tint(DukesTheme.accent).scaleEffect(0.8)
                            } else {
                                Image(systemName: "creditcard")
                            }
                            Text("Manage Membership")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DukesTheme.textTertiary)
                        }
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.accent)
                    }
                    .disabled(isLoadingPortal)

                    if let portalError {
                        Text(portalError)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.error)
                    }
                }
            }
        }
    }

    /// The line under "Dukes Membership": what this member actually pays.
    private func membershipTerms(_ profile: Profile) -> String {
        if profile.isAdmin { return "Complimentary — admin" }
        if profile.membershipComped { return "Complimentary — founding member" }
        if let days = profile.trialDaysRemaining {
            return days == 0 ? "Free trial — ends today, then $15 / month"
                             : "Free trial — \(days) day\(days == 1 ? "" : "s") left, then $15 / month"
        }
        return "$15 / month"
    }

    /// The Stripe customer portal only exists for members with a subscription;
    /// comped members and members still inside a trial have none yet.
    private func showsPortalButton(_ profile: Profile) -> Bool {
        guard !profile.hasComplimentaryAccess else { return false }
        return profile.subscriptionStatus != nil || profile.hasActiveMembership
    }

    @ViewBuilder
    private func membershipStatusPill(_ profile: Profile) -> some View {
        let info: (label: String, color: Color) = {
            if profile.hasComplimentaryAccess { return ("Complimentary", DukesTheme.gold) }
            if let days = profile.trialDaysRemaining {
                return (days == 0 ? "Trial ends today" : "Trial · \(days)d left", DukesTheme.gold)
            }
            switch profile.subscriptionStatus {
            case "active", "trialing": return ("Active", Color(hex: 0x6FBF8B))
            case "past_due", "unpaid": return ("Payment due", DukesTheme.error)
            case "canceled": return ("Canceled", DukesTheme.textTertiary)
            default: return profile.hasActiveMembership
                ? ("Active", Color(hex: 0x6FBF8B))
                : ("Inactive", DukesTheme.textTertiary)
            }
        }()
        Text(info.label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(info.color)
            .padding(.horizontal, DukesTheme.Spacing.sm)
            .padding(.vertical, 4)
            .background(info.color.opacity(0.15))
            .clipShape(Capsule())
    }

    private func openPortal() async {
        portalError = nil
        isLoadingPortal = true
        defer { isLoadingPortal = false }
        do {
            let url = try await StripeService.shared.createPortalURL()
            openURL(url)
        } catch {
            portalError = friendlyMessage(for: error)
        }
    }

    private var accountManagement: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            Divider().overlay(DukesTheme.hairline)
                .padding(.vertical, DukesTheme.Spacing.sm)

            if let deleteError {
                Text(deleteError)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.error)
            }

            Button {
                showDeleteConfirm = true
            } label: {
                Text(isDeleting ? "Deleting…" : "Delete Account")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
            .disabled(isDeleting)

            Text("Permanently deletes your membership and all associated data.")
                .font(.system(size: 11))
                .foregroundStyle(DukesTheme.textTertiary)
                .multilineTextAlignment(.center)
        }
        .confirmationDialog(
            "Delete your account?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your membership, profile, and data. This can't be undone.")
        }
    }

    private func deleteAccount() async {
        deleteError = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await AccountService.shared.deleteAccount()
            // The account is gone; clear the local session (routes to sign-in).
            try? await session.signOut()
        } catch {
            deleteError = friendlyMessage(for: error)
        }
    }

    // MARK: Admin tools

    private var adminSection: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("Admin").sectionHeaderStyle()

                NavigationLink {
                    AdminHubView()
                } label: {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        Image(systemName: "slider.horizontal.3")
                        Text("Admin Panel")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DukesTheme.textTertiary)
                    }
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textPrimary)
                }

                Divider().overlay(DukesTheme.hairline)

                Button {
                    showResetConfirm = true
                } label: {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        Image(systemName: "arrow.counterclockwise")
                        Text("Reset Onboarding")
                        Spacer()
                    }
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.accent)
                }
                .disabled(isSigningOut)

                Text("Signs you out and returns to the start of the onboarding flow.")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
        .confirmationDialog(
            "Reset onboarding?",
            isPresented: $showResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Reset & Sign Out", role: .destructive) {
                Task {
                    isSigningOut = true
                    try? await session.signOut()
                    isSigningOut = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out and returned to the sign-in screen.")
        }
    }

    @ViewBuilder
    private func detailRow(label: String, value: String?, shown: Bool) -> some View {
        let display = (value?.isEmpty == false) ? value! : "—"
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
            HStack {
                Text(label).sectionHeaderStyle()
                Spacer()
                if !shown {
                    Text("Hidden")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
            }
            Text(display)
                .font(.dukesBody())
                .foregroundStyle(shown ? DukesTheme.textPrimary : DukesTheme.textTertiary)
        }
    }

    @ViewBuilder
    private func interestsRow(_ interests: [String]) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Text("Interests").sectionHeaderStyle()
            if interests.isEmpty {
                Text("—")
                    .font(.dukesBody())
                    .foregroundStyle(DukesTheme.textTertiary)
            } else {
                FlowChips(items: interests)
            }
        }
    }
}

/// Simple wrapping chip layout for tags/interests.
struct FlowChips: View {
    let items: [String]

    var body: some View {
        FlexibleWrap(spacing: DukesTheme.Spacing.sm, lineSpacing: DukesTheme.Spacing.sm) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textPrimary)
                    .padding(.horizontal, DukesTheme.Spacing.md)
                    .padding(.vertical, 6)
                    .background(DukesTheme.surfaceElevated)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(DukesTheme.border, lineWidth: 1))
            }
        }
    }
}

#if DEBUG
#Preview("Member") {
    MyProfileView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}

#Preview("Admin") {
    var admin = Profile.preview
    admin.isAdmin = true
    return MyProfileView()
        .environment(SessionViewModel(previewRoute: .approved, profile: admin))
}
#endif
