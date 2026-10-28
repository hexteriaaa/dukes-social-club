//
//  EventsView.swift
//  Dukes
//
//  Upcoming and past Dukes events. Tapping opens the event detail; a tapped
//  event notification opens it too (via NotificationRouter). Events with a
//  limit show "Full" or "3 spots left".
//

import SwiftUI

struct EventsView: View {
    @Environment(NotificationRouter.self) private var router: NotificationRouter?
    @State private var vm = EventsViewModel()
    @State private var path: [Event] = []

    var body: some View {
        NavigationStack(path: $path) {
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
        .onChange(of: path) { old, new in
            // Back on the list after an event: an RSVP or an admin move may
            // have changed the spots left, so refresh the badges.
            if new.isEmpty && !old.isEmpty {
                Task { await vm.refreshSpotCounts() }
            }
        }
        .onAppear { openRequestedEvent(router?.pending) }
        .onChange(of: router?.pending) { _, destination in openRequestedEvent(destination) }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DukesTheme.Spacing.lg) {
                if !vm.upcoming.isEmpty {
                    eventSection("Upcoming", events: vm.upcoming, showsSpots: true)
                }
                if !vm.past.isEmpty {
                    eventSection("Past", events: vm.past, showsSpots: false)
                }
            }
            .padding(.horizontal, DukesTheme.Spacing.lg)
            .padding(.vertical, DukesTheme.Spacing.md)
        }
        .dukesRefreshable { await vm.load() }
    }

    private func eventSection(_ title: String, events: [Event], showsSpots: Bool) -> some View {
        VStack(alignment: .leading, spacing: DukesTheme.Spacing.md) {
            Text(title).sectionHeaderStyle()
            ForEach(events) { event in
                NavigationLink(value: event) {
                    EventRow(event: event, spots: showsSpots ? vm.spots(for: event) : nil)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A tapped event notification: open that event (fetching it if the list
    /// hasn't loaded it), or just show the list when there's no id.
    private func openRequestedEvent(_ destination: NotificationRouter.Destination?) {
        guard case .event(let id) = destination, let router else { return }
        router.clear()
        guard let id else {
            path = []
            return
        }
        Task {
            let known = vm.events.first { $0.id == id }
            let event: Event?
            if let known {
                event = known
            } else {
                event = try? await EventService.shared.fetchEvent(id: id)
            }
            // A deleted event simply leaves the list showing.
            path = event.map { [$0] } ?? []
        }
    }
}

private struct EventRow: View {
    let event: Event
    /// Going against the limit, for upcoming events (badge when nearly full).
    var spots: EventSpotCount? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(urlString: event.coverImageURL, height: 150, cornerRadius: 0)

            VStack(alignment: .leading, spacing: DukesTheme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: DukesTheme.Spacing.sm) {
                    Text(event.title)
                        .font(.dukesHeadline())
                        .foregroundStyle(DukesTheme.textPrimary)
                    Spacer(minLength: 0)
                    if let spots, let badge = spots.badgeText {
                        let tint = spots.isFull ? DukesTheme.gold : DukesTheme.accent
                        Text(badge)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(tint)
                            .padding(.horizontal, DukesTheme.Spacing.sm)
                            .padding(.vertical, 4)
                            .background(tint.opacity(0.15))
                            .clipShape(Capsule())
                            .fixedSize()
                    }
                }
                Label(event.shortScheduleText, systemImage: "clock")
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
        .environment(NotificationRouter())
}
#endif
