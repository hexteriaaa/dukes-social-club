//
//  ManagePartnersView.swift
//  Dukes
//
//  Admin list of all partners with add / edit / delete.
//

import SwiftUI

struct ManagePartnersView: View {
    @State private var vm = PartnersViewModel()
    @State private var showingCreate = false
    @State private var editingPartner: Partner?

    var body: some View {
        Group {
            switch vm.state {
            case .idle, .loading:
                DukesLoadingView()
            case .failed(let message):
                DukesErrorView(message: message) { Task { await vm.load() } }
            case .loaded:
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dukesBackground()
        .navigationTitle("Manage Partners")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreate = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(DukesTheme.accent)
                }
            }
        }
        .sheet(isPresented: $showingCreate) {
            PartnerFormView(partner: nil) { Task { await vm.load() } }
        }
        .sheet(item: $editingPartner) { partner in
            PartnerFormView(partner: partner) { Task { await vm.load() } }
        }
        .task { await vm.load() }
    }

    @ViewBuilder
    private var content: some View {
        if vm.partners.isEmpty {
            DukesEmptyView(systemImage: "sparkles", message: "No partners yet.\nTap + to add one.")
        } else {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.sm) {
                    ForEach(vm.partners) { partner in
                        Button {
                            editingPartner = partner
                        } label: {
                            DukesCard {
                                HStack(spacing: DukesTheme.Spacing.md) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(partner.name)
                                            .font(.dukesHeadline())
                                            .foregroundStyle(DukesTheme.textPrimary)
                                        if let category = partner.category, !category.isEmpty {
                                            Text(category)
                                                .font(.dukesCaption())
                                                .foregroundStyle(DukesTheme.textSecondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "pencil")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DukesTheme.textTertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DukesTheme.Spacing.lg)
                .padding(.vertical, DukesTheme.Spacing.md)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ManagePartnersView()
    }
}
#endif
