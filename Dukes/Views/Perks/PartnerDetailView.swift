//
//  PartnerDetailView.swift
//  Dukes
//
//  A single partner: image, description, the member perk, and how to redeem.
//

import SwiftUI

struct PartnerDetailView: View {
    let partner: Partner

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                RemoteImage(urlString: partner.imageURL, height: 200)

                VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                    if let category = partner.category, !category.isEmpty {
                        Text(category).sectionHeaderStyle()
                    }
                    Text(partner.name)
                        .font(.dukesTitle())
                        .foregroundStyle(DukesTheme.textPrimary)
                    if let address = partner.address, !address.isEmpty {
                        addressLink(address)
                    }
                }

                if let description = partner.description, !description.isEmpty {
                    section("About") {
                        Text(description)
                            .font(.dukesBody())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                }

                // Member perk — highlighted with the gold accent.
                if let perk = partner.perkDescription, !perk.isEmpty {
                    VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
                        Text("Member Perk").sectionHeaderStyle()
                        Text(perk)
                            .font(.dukesBody())
                            .foregroundStyle(DukesTheme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DukesTheme.Spacing.md)
                            .background(DukesTheme.gold.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous)
                                    .strokeBorder(DukesTheme.gold.opacity(0.4), lineWidth: 1)
                            )
                    }
                }

                if let redeem = partner.redemptionInstructions, !redeem.isEmpty {
                    section("How to Redeem") {
                        Text(redeem)
                            .font(.dukesBody())
                            .foregroundStyle(DukesTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle(partner.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
    }

    @ViewBuilder
    private func addressLink(_ address: String) -> some View {
        let query = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://maps.apple.com/?q=\(query)") {
            Link(destination: url) {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.accent)
            }
        } else {
            Label(address, systemImage: "mappin.and.ellipse")
                .font(.dukesCaption())
                .foregroundStyle(DukesTheme.textSecondary)
        }
    }

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.sm) {
            Text(title).sectionHeaderStyle()
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PartnerDetailView(partner: .preview)
    }
}
#endif
