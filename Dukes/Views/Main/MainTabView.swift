//
//  MainTabView.swift
//  Dukes
//
//  The approved-member app shell: Home, Events, Members, Perks and Card.
//  A tapped push notification switches to the tab that shows it; that tab
//  then opens the event, post or screen (see NotificationRouter).
//

import SwiftUI

struct MainTabView: View {
    @Environment(NotificationRouter.self) private var router: NotificationRouter?
    @State private var selection: MainTab = .home

    enum MainTab: Hashable {
        case home, events, members, perks, card
    }

    var body: some View {
        // iPhone shows at most five tabs — a sixth collapses into an unstyled
        // system "More" screen, which buried Perks and Members. Profile sits
        // behind the Home avatar and the Gallery behind the Home photo button,
        // keeping the bar at exactly five.
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(MainTab.home)

            EventsView()
                .tabItem { Label("Events", systemImage: "calendar") }
                .tag(MainTab.events)

            MembersView()
                .tabItem { Label("Members", systemImage: "person.2") }
                .tag(MainTab.members)

            PartnersView()
                .tabItem { Label("Perks", systemImage: "sparkles") }
                .tag(MainTab.perks)

            MembershipCardView()
                .tabItem { Label("Card", systemImage: "creditcard") }
                .tag(MainTab.card)
        }
        .tint(DukesTheme.accent)
        // A notification tapped before the club was on screen (a cold
        // launch) is waiting in the router when this appears.
        .onAppear { showTab(for: router?.pending) }
        .onChange(of: router?.pending) { _, destination in showTab(for: destination) }
    }

    /// Switch to the tab that owns the destination. The tab opens it and
    /// clears the request.
    private func showTab(for destination: NotificationRouter.Destination?) {
        guard let destination else { return }
        switch destination {
        case .event:
            selection = .events
        case .home, .post, .membership, .adminRequests, .adminReports:
            selection = .home
        }
    }
}

#if DEBUG
#Preview {
    MainTabView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
        .environment(NotificationRouter())
}
#endif
