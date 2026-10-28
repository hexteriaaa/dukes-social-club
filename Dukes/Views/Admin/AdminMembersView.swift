//
//  AdminMembersView.swift
//  Dukes
//
//  Admin Panel → Members: every approved member with their number and
//  standing (Admin / Complimentary / Trial until Jan 1 / Paying / Payment
//  due / Unpaid), searchable and filterable. Tapping a row opens the
//  member's page with the admin controls; Select mode changes many members'
//  free-trial end dates at once.
//

import SwiftUI

struct AdminMembersView: View {
    @State private var vm = AdminMembersViewModel()
    @State private var showTrialSheet = false

    var body: some View {
        Group {
            switch vm.state {
            case .idle, .loading:
                DukesLoadingView()
            case .failed(let message):
                DukesErrorView(message: message) { Task { await vm.load() } }
            case .loaded:
                if vm.members.isEmpty {
                    DukesEmptyView(systemImage: "person.3", message: "No approved members yet.")
                } else {
                    roster
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Members")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .searchable(text: $vm.searchText, prompt: "Search name, email, number")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if case .loaded = vm.state, !vm.members.isEmpty {
                    Button(vm.isSelecting ? "Done" : "Select") {
                        withAnimation { vm.toggleSelecting() }
                    }
                    .foregroundStyle(DukesTheme.accent)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if vm.isSelecting {
                selectionBar
            }
        }
        .sheet(isPresented: $showTrialSheet) {
            TrialEndSheet(subject: vm.selectionSubject, canEndTrial: vm.selectionHasTrial) { end in
                try await vm.setTrialEnd(end)
            }
        }
        .task { await vm.load() }
    }

    // MARK: Roster

    private var roster: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                filterChips
                    .padding(.bottom, DukesTheme.Spacing.xs)

                if let info = vm.infoMessage {
                    Button {
                        vm.infoMessage = nil
                    } label: {
                        Label(info, systemImage: "checkmark.circle")
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }

                if vm.shown.isEmpty {
                    DukesEmptyView(systemImage: "magnifyingglass", message: "No members match.")
                        .padding(.top, DukesTheme.Spacing.lg)
                } else {
                    ForEach(vm.shown) { member in
                        row(member)
                    }
                    Text(vm.countLabel)
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DukesTheme.Spacing.sm)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .dukesRefreshable { await vm.load() }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DukesTheme.Spacing.sm) {
                ForEach(RosterFilter.allCases) { filter in
                    let isSelected = vm.filter == filter
                    Button {
                        vm.filter = filter
                    } label: {
                        Text("\(filter.label) · \(vm.count(for: filter))")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isSelected ? DukesTheme.background : DukesTheme.textPrimary)
                            .padding(.horizontal, DukesTheme.Spacing.md)
                            .padding(.vertical, 7)
                            .background(isSelected ? DukesTheme.accent : DukesTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(DukesTheme.border, lineWidth: isSelected ? 0 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ member: RosterMember) -> some View {
        if vm.isSelecting {
            Button {
                vm.toggle(member)
            } label: {
                RosterRow(member: member, selection: vm.selection.contains(member.id))
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                MemberDetailView(member: vm.detailMember(for: member)) {
                    Task { await vm.load() }
                }
            } label: {
                RosterRow(member: member, selection: nil)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Select mode

    private var selectionBar: some View {
        VStack(spacing: DukesTheme.Spacing.sm) {
            HStack(spacing: DukesTheme.Spacing.md) {
                Button("Select all on trial") { vm.selectAllOnTrial() }
                Button("Select all shown") { vm.selectAllShown() }
                Spacer(minLength: 0)
                if !vm.selection.isEmpty {
                    Button("Clear") { vm.clearSelection() }
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DukesTheme.accent)

            DukesPrimaryButton(
                title: vm.selection.isEmpty ? "Change Trial Date" : "Change Trial Date · \(vm.selection.count)",
                isEnabled: !vm.selection.isEmpty
            ) {
                showTrialSheet = true
            }
        }
        .padding(.horizontal, DukesTheme.Spacing.lg)
        .padding(.top, DukesTheme.Spacing.md)
        .padding(.bottom, DukesTheme.Spacing.sm)
        .background(
            DukesTheme.background
                .overlay(Rectangle().fill(DukesTheme.hairline).frame(height: 1), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - Row

private struct RosterRow: View {
    let member: RosterMember
    /// nil outside Select mode; otherwise whether this row is checked.
    let selection: Bool?

    var body: some View {
        DukesCard {
            HStack(spacing: DukesTheme.Spacing.md) {
                if let selection {
                    Image(systemName: selection ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(selection ? DukesTheme.accent : DukesTheme.textTertiary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DukesTheme.Spacing.sm) {
                        Text(member.displayName)
                            .font(.dukesHeadline())
                            .foregroundStyle(DukesTheme.textPrimary)
                            .lineLimit(1)
                        if let number = member.formattedMemberNumber {
                            Text(number)
                                .font(.system(size: 11, weight: .regular))
                                .tracking(1)
                                .foregroundStyle(DukesTheme.textTertiary)
                        }
                    }
                    if let email = member.email, !email.isEmpty {
                        Text(email)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: DukesTheme.Spacing.sm)

                Text(member.standingText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(member.standingColor)
                    .padding(.horizontal, DukesTheme.Spacing.sm)
                    .padding(.vertical, 4)
                    .background(member.standingColor.opacity(0.15))
                    .clipShape(Capsule())
                    .fixedSize()

                if selection == nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DukesTheme.textTertiary)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AdminMembersView()
    }
    .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
