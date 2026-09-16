//
//  ComingSoonView.swift
//  Dukes
//
//  Placeholder for tabs that arrive in later phases, styled to match the app.
//

import SwiftUI

struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let note: String

    var body: some View {
        NavigationStack {
            VStack(spacing: DukesTheme.Spacing.md) {
                Spacer()
                Image(systemName: systemImage)
                    .font(.system(size: 34, weight: .ultraLight))
                    .foregroundStyle(DukesTheme.accent)
                Text("Coming Soon")
                    .sectionHeaderStyle()
                Text(note)
                    .font(.dukesBody())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(DukesTheme.textSecondary)
                    .padding(.horizontal, DukesTheme.Spacing.xl)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dukesBackground()
            .navigationTitle(title)
            .toolbarBackground(DukesTheme.background, for: .navigationBar)
        }
    }
}

#if DEBUG
#Preview {
    ComingSoonView(title: "Events", systemImage: "calendar", note: "Arrives in Phase 2.")
}
#endif
