//
//  EventsView.swift
//  Dukes
//
//  Upcoming and past Dukes events. Tapping opens the event detail.
//

import SwiftUI

struct EventsView: View {
    @State private var vm = EventsViewModel()

    var body: some View {
        NavigationStack {
            Group {
                switch vm.state {
                case .idle, .loading:
                    DukesLoadingView()
                case .failed(let message):
                    DukesErrorView(message: message) { Task { await vm.load() } }
                case .loaded:
                    if vm.events.isEmpty {
                        DukesEmptyView(systemImage: "calendar", message: "No events yet.\nCheck back soon.")
                    } else {
                        list
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle("Events")
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
            .navigationDestination(for: Event.self) { event in
                EventDetailView(event: event)
            }
        }
        .task { await vm.load() }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                if !vm.upcoming.isEmpty {
                    eventSection("Upcoming", events: vm.upcoming)
                }
                if !vm.past.isEmpty {
                    eventSection("Past", events: vm.past)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .refreshable { await vm.load() }
    }

    private func eventSection(_ title: String, events: [Event]) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
            Text(title).sectionHeaderStyle()
            ForEach(events) { event in
                NavigationLink(value: event) {
                    EventRow(event: event)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct EventRow: View {
    let event: Event

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(urlString: event.coverImageURL, height: 150, cornerRadius: 0)

            VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                Text(event.title)
                    .font(.dukesHeadline())
                    .foregroundStyle(DukesTheme.textPrimary)
                Label(event.startsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.dukesCaption())
                    .foregroundStyle(DukesTheme.textSecondary)
                if let location = event.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .font(.dukesCaption())
                        .foregroundStyle(DukesTheme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DukesTheme.Spacing.md)
        }
        .background(DukesTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DukesTheme.Radius.card, style: .continuous)
                .strokeBorder(DukesTheme.hairline, lineWidth: 1)
        )
    }
}

#if DEBUG
#Preview {
    EventsView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
