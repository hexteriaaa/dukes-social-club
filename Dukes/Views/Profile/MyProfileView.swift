//
//  MyProfileView.swift
//  Dukes
//
//  Shows the signed-in member's profile with an entry point to edit it,
//  their membership terms, notification settings, and (admins) the Admin
//  Panel.
//

import SwiftUI

struct MyProfileView: View {
    @Environment(SessionViewModel.self) private var session
    @Environment(\.openURL) private var openURL
    /// Admin screens pushed on this sheet. HomeView sets it to open the
    /// Admin Panel from a tapped admin notification.
    @Binding var adminPath: [AdminDestination]
    @State private var isEditing = false
    @State private var isSigningOut = false
    @State private var isLoadingPortal = false
    @State private var portalError: String?
    @State private var showGuidelines = false
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack(path: $adminPath) {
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
            .navigationDestination(for: AdminDestination.self) { destination in
                destination.view
            }
            // For the membership terms line (cached for the session).
            .task { await MembershipPriceService.shared.load() }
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

                NotificationSettingsCard(profile: profile)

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

                if profile.hasComplimentaryAccess && profile.isBeingBilled {
                    // Comping doesn't cancel an existing Stripe subscription.
                    Text("You’re a complimentary member but still have a paid subscription. Cancel it in Manage Membership to stop being charged.")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.gold)
                        .fixedSize(horizontal: false, vertical: true)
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

    /// The line under "Dukes Membership": what this member actually pays. The
    /// amount comes from Stripe; until it loads the line simply omits it.
    private func membershipTerms(_ profile: Profile) -> String {
        if profile.isAdmin { return "Complimentary — admin" }
        if profile.membershipComped { return "Complimentary — founding member" }
        let price = MembershipPriceService.shared.price?.longText
        // Someone already paying is billed now, even if a trial was also granted.
        if !profile.hasPaidSubscription, profile.isOnTrial, let trialEndsAt = profile.trialEndsAt {
            // "Free trial until Jan 1, then $15 / month" (a New York date).
            let trial = "Free trial until \(ClubTime.shortDate(trialEndsAt))"
            return price.map { "\(trial), then \($0)" } ?? trial
        }
        return price ?? "Paid membership"
    }

    /// Anyone with a Stripe subscription that could still bill them gets the
    /// portal — including comped members, who may need to cancel an old one.
    private func showsPortalButton(_ profile: Profile) -> Bool {
        profile.hasLiveSubscription
    }

    @ViewBuilder
    private func membershipStatusPill(_ profile: Profile) -> some View {
        let info: (label: String, color: Color) = {
            if profile.hasComplimentaryAccess { return ("Complimentary", DukesTheme.gold) }
            if !profile.hasPaidSubscription, let days = profile.trialDaysRemaining {
                return (days == 0 ? "Trial ends today" : "Trial · \(days)d left", DukesTheme.gold)
            }
            // Canceled in the Stripe portal but paid up until then.
            if let cancelsOn = profile.pendingCancellationDate,
               profile.subscriptionStatus == "active" || profile.subscriptionStatus == "trialing" {
                return ("Active · cancels \(ClubTime.shortDate(cancelsOn))", DukesTheme.gold)
            }
            switch profile.subscriptionStatus {
            case "active", "trialing": return ("Active", DukesTheme.success)
            case "past_due", "unpaid": return ("Payment due", DukesTheme.error)
            case "incomplete": return ("Pending", DukesTheme.textTertiary)
            case "paused": return ("Paused", DukesTheme.textTertiary)
            case "canceled": return ("Canceled", DukesTheme.textTertiary)
            default: return ("Inactive", DukesTheme.textTertiary)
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

            DeleteAccountButton()

            Text("Permanently deletes your membership and all associated data.")
                .font(.system(size: 11))
                .foregroundStyle(DukesTheme.textTertiary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: Admin tools

    private var adminSection: some View {
        DukesCard {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
                Text("Admin").sectionHeaderStyle()

                NavigationLink(value: AdminDestination.hub) {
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

            }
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
/// Holds the admin path a preview's MyProfileView navigates with.
private struct MyProfilePreview: View {
    let profile: Profile
    @State private var adminPath: [AdminDestination] = []

    var body: some View {
        MyProfileView(adminPath: $adminPath)
            .environment(SessionViewModel(previewRoute: .approved, profile: profile))
    }
}

#Preview("Member") {
    MyProfilePreview(profile: .preview)
}

#Preview("Admin") {
    var admin = Profile.preview
    admin.isAdmin = true
    return MyProfilePreview(profile: admin)
}
#endif
