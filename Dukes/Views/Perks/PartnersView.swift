//
//  PartnersView.swift
//  Dukes
//
//  Partner perks, grouped by category. Tapping a partner opens its detail.
//

import SwiftUI

struct PartnersView: View {
    @State private var vm = PartnersViewModel()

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
                    if vm.partners.isEmpty {
                        DukesEmptyView(
                            systemImage: "sparkles",
                            message: "No partner perks yet.\nCheck back soon."
                        )
                    } else {
                        list
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Partner Perks")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .navigationDestination(for: Partner.self) { partner in
                PartnerDetailView(partner: partner)
            }
        }
        .task { await vm.load() }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                ForEach(vm.grouped, id: \.category) { group in
                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                        Text(group.category).sectionHeaderStyle()
                        ForEach(group.partners) { partner in
                            NavigationLink(value: partner) {
                                PartnerRow(partner: partner)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .dukesRefreshable { await vm.load() }
    }
}

private struct PartnerRow: View {
    let partner: Partner

    var body: some View {
        DukesCard {
            HStack(spacing: DukesTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                    Text(partner.name)
                        .font(.dukesHeadline())
                        .foregroundStyle(DukesTheme.textPrimary)
                    if let perk = partner.perkDescription, !perk.isEmpty {
                        Text(perk)
                            .font(.dukesCaption())
                            .foregroundStyle(DukesTheme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: DukesTheme.Spacing.sm)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DukesTheme.textTertiary)
            }
        }
    }
}

#if DEBUG
#Preview {
    PartnersView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
