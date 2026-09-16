//
//  MainTabView.swift
//  Dukes
//
//  The approved-member app shell. Home and My Profile are built in Phase 1;
//  the remaining tabs are placeholders until Phase 2/3.
//

import SwiftUI

struct MainTabView: View {
    var body: some View {
        // iPhone shows at most five tabs — a sixth collapses into an unstyled
        // system "More" screen, which buried Perks and Members. Profile sits
        // behind the Home avatar and the Gallery behind the Home photo button,
        // keeping the bar at exactly five.
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }

            EventsView()
                .tabItem { Label("Events", systemImage: "calendar") }

            MembersView()
                .tabItem { Label("Members", systemImage: "person.2") }

            PartnersView()
                .tabItem { Label("Perks", systemImage: "sparkles") }

            MembershipCardView()
                .tabItem { Label("Card", systemImage: "creditcard") }
        }
        .tint(DukesTheme.accent)
    }
}

#if DEBUG
#Preview {
    MainTabView()
        .environment(SessionViewModel(previewRoute: .approved, profile: .preview))
}
#endif
