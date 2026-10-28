//
//  MembersView.swift
//  Dukes
//
//  The private member directory: a searchable A–Z list of approved members.
//  Tapping a member opens their profile as other members see it.
//

import SwiftUI

struct MembersView: View {
    @Environment(SessionViewModel.self) private var session
    @State private var vm = MembersViewModel()

    var body: some View {
        NavigationStack {
            Group {
                switch vm.state {
                case .idle, .loading:
                    DukesLoadingView()
                case .failed(let message):
                    DukesErrorView(message: message) {
                        Task { await vm.load() }
                    }
                case .loaded:
                    if vm.members.isEmpty {
                        DukesEmptyView(
                            systemImage: "person.2",
                            message: "No members yet.\nThe directory fills in as members are approved."
                        )
                    } else {
                        directory
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Members")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .searchable(text: $vm.searchText, prompt: "Search name, work, neighborhood")
            .navigationDestination(for: DirectoryMember.self) { member in
                // An admin's change (number, year, removal) refreshes the list.
                MemberDetailView(member: member) {
                    Task { await vm.load() }
                }
            }
        }
        .task { await vm.load() }
    }

    private var directory: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DukesTheme.Spacing.lg, pinnedViews: [.sectionHeaders]) {
                if vm.sections.isEmpty {
                    DukesEmptyView(
                        systemImage: "magnifyingglass",
                        message: "No members match “\(vm.searchText)”."
                    )
                    .padding(.top, DukesTheme.Spacing.xl)
                } else {
                    ForEach(vm.sections, id: \.key) { section in
                        Section {
                            VStack(spacing: DukesTheme.Spacing.sm) {
                                ForEach(section.members) { member in
                                    NavigationLink(value: member) {
                                        MemberRow(
                                            member: member,
                                            isYou: member.id == session.profile?.id
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, DukesTheme.Spacing.lg)
                        } header: {
                            sectionHeader(section.key)
                        }
                    }

                    Text(vm.countLabel)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, DukesTheme.Spacing.sm)
                        .padding(.bottom, DukesTheme.Spacing.lg)
                }
            }
            .padding(.top, DukesTheme.Spacing.sm)
        }
        .dukesRefreshable { await vm.load() }
    }

    private func sectionHeader(_ key: String) -> some View {
        Text(key)
            .sectionHeaderStyle()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.sm)
            .background(DukesTheme.background)
    }
}

// MARK: - Row

private struct MemberRow: View {
    let member: DirectoryMember
    let isYou: Bool

    var body: some View {
        DukesCard {
            HStack(spacing: DukesTheme.Spacing.md) {
                AvatarView(
                    urlString: member.photoURL,
                    fallbackInitial: member.displayName,
                    size: 52
                )

                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        Text(member.displayName)
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                        if isYou {
                            Text("You")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DukesTheme.background)
                                .padding(.horizontal, DukesTheme.Spacing.sm)
                                .padding(.vertical, 2)
                                .background(DukesTheme.accent)
                                .clipShape(Capsule())
                        }
                    }
                    if let subtitle = member.subtitle {
                        Text(subtitle)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: DukesTheme.Spacing.sm)

                if let number = member.formattedMemberNumber {
                    Text(number)
                        .font(.system(size: 11, weight: .regular))
                        .tracking(1)
                        .foregroundStyle(DukesTheme.textTertiary)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }
}

#if DEBUG
#Preview {
    MembersView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
