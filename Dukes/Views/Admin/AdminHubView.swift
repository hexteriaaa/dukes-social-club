//
//  AdminHubView.swift
//  Dukes
//
//  The admin control center: member approvals, the member roster, and
//  content management. Only reachable by admins (gated where it's linked
//  from).
//

import SwiftUI

/// Admin screens that can be opened programmatically — My Profile pushes
/// them when a tapped admin notification asks for Pending Requests or
/// Reports.
enum AdminDestination: Hashable {
    case hub
    case requests
    case reports

    @ViewBuilder
    var view: some View {
        switch self {
        case .hub: AdminHubView()
        case .requests: AdminRequestsView()
        case .reports: AdminReportsView()
        }
    }
}

struct AdminHubView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                section("Members") {
                    AdminLink(title: "Pending Requests", systemImage: "person.badge.clock") {
                        AdminRequestsView()
                    }
                    AdminLink(title: "Members", systemImage: "person.3") {
                        AdminMembersView()
                    }
                }

                section("Content") {
                    AdminLink(title: "Manage Announcements", systemImage: "megaphone") {
                        ManageAnnouncementsView()
                    }
                    AdminLink(title: "Manage Events", systemImage: "calendar") {
                        ManageEventsView()
                    }
                    AdminLink(title: "Manage Partners", systemImage: "sparkles") {
                        ManagePartnersView()
                    }
                    AdminLink(title: "Manage Gallery", systemImage: "photo.on.rectangle.angled") {
                        ManageGalleryView()
                    }
                }

                section("Moderation") {
                    AdminLink(title: "Reports", systemImage: "flag") {
                        AdminReportsView()
                    }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Admin Panel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
    }

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Text(title).sectionHeaderStyle()
            VStack(spacing: DukesTheme.Spacing.sm) {
                content()
            }
        }
    }
}

/// A single navigable admin action rendered as a card.
private struct AdminLink<Destination: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            DukesCard {
                HStack(spacing: DukesTheme.Spacing.md) {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(DukesTheme.accent)
                        .frame(width: 24)
                    Text(title)
                        .font(.dukesBody())
                        .foregroundStyle(DukesTheme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AdminHubView()
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
