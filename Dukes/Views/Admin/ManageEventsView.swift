//
//  ManageEventsView.swift
//  Dukes
//
//  Admin list of all events with add / edit / delete.
//

import SwiftUI

struct ManageEventsView: View {
    @State private var vm = EventsViewModel()
    @State private var showingCreate = false
    @State private var editingEvent: Event?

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
        .navigationTitle("Manage Events")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DukesTheme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingCreate = true } label: {
                    Image(systemName: "plus").foregroundStyle(DukesTheme.accent)
                }
            }
        }
        .sheet(isPresented: $showingCreate) {
            EventFormView(event: nil) { Task { await vm.load() } }
        }
        .sheet(item: $editingEvent) { event in
            EventFormView(event: event) { Task { await vm.load() } }
        }
        .task { await vm.load() }
    }

    @ViewBuilder
    private var content: some View {
        if vm.events.isEmpty {
            DukesEmptyView(systemImage: "calendar", message: "No events yet.\nTap + to create one.")
        } else {
            ScrollView {
                VStack(spacing: DukesTheme.Spacing.sm) {
                    ForEach(vm.events) { event in
                        Button {
                            editingEvent = event
                        } label: {
                            DukesCard {
                                HStack(spacing: DukesTheme.Spacing.md) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.title)
                                            .font(.dukesHeadline())
                                            .foregroundStyle(DukesTheme.textPrimary)
                                        Text(event.startsAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.dukesCaption())
                                            .foregroundStyle(DukesTheme.textSecondary)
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
        ManageEventsView()
    }
}
#endif
